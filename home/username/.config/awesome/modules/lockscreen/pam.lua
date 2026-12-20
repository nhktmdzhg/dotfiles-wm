-- PAM authentication through LuaJIT FFI

---@diagnostic disable: undefined-field
local ffi = require('ffi')
local jit = require('jit')

local PAM_SUCCESS = 0
local PAM_BUF_ERR = 5
local PAM_AUTH_ERR = 7
local PAM_CONV_ERR = 19

local PAM_PROMPT_ECHO_OFF = 1
local PAM_PROMPT_ECHO_ON = 2
local PAM_ERROR_MSG = 3
local PAM_TEXT_INFO = 4

-- /etc/pam.d/login has full auth and account stacks; /etc/pam.d/awesome has no
-- account stack, which pam_acct_mgmt needs.
local SERVICE = 'login'

ffi.cdef([[
	typedef unsigned int uid_t;

	struct passwd {
		char *pw_name;
		char *pw_passwd;
		uid_t pw_uid;
		uid_t pw_gid;
		char *pw_gecos;
		char *pw_dir;
		char *pw_shell;
	};

	uid_t getuid(void);
	struct passwd *getpwuid(uid_t uid);

	typedef struct pam_handle pam_handle_t;

	struct pam_message {
		int msg_style;
		const char *msg;
	};

	struct pam_response {
		char *resp;
		int resp_retcode;
	};

	struct pam_conv {
		int (*conv)(int num_msg, const struct pam_message **msg,
			struct pam_response **resp, void *appdata_ptr);
		void *appdata_ptr;
	};

	int pam_start(const char *service_name, const char *user,
		const struct pam_conv *pam_conversation, pam_handle_t **pamh);
	int pam_authenticate(pam_handle_t *pamh, int flags);
	int pam_acct_mgmt(pam_handle_t *pamh, int flags);
	int pam_end(pam_handle_t *pamh, int pam_status);
	const char *pam_strerror(pam_handle_t *pamh, int errnum);

	void *calloc(size_t nmemb, size_t size);
	void free(void *ptr);
	char *strdup(const char *s);
]])

local pam_ok, libpam = pcall(ffi.load, 'pam')
if not pam_ok then
	libpam = nil
end

-- Keeps the per-attempt callback reachable while libpam holds its function
-- pointer; a collected callback would crash the process.
local active_conv = nil

--- Resolves the login name of the process owner.
-- @return string|nil Login name, nil when no passwd entry is available.
local function current_user()
	local pw = ffi.C.getpwuid(ffi.C.getuid())

	if pw ~= nil and pw.pw_name ~= nil then
		return ffi.string(pw.pw_name)
	end

	return os.getenv('USER')
end

--- Builds the PAM conversation callback answering prompts with one password.
-- @param user string Login name, answers PAM_PROMPT_ECHO_ON.
-- @param password string Password, answers PAM_PROMPT_ECHO_OFF.
-- @return cdata Callback cast to the struct pam_conv conv signature.
local function new_conv(user, password)
	return ffi.cast('int (*)(int, const struct pam_message **, struct pam_response **, void *)',
		function(num_msg, msg, resp)
			-- On failure *resp must stay untouched (NULL): libpam frees only
			-- the array handed back on success.
			resp[0] = nil

			if num_msg <= 0 then
				return PAM_CONV_ERR
			end

			-- libpam frees this array and every resp string itself, so they
			-- must come from the C heap, never from Lua memory.
			local replies = ffi.cast('struct pam_response *',
				ffi.C.calloc(num_msg, ffi.sizeof('struct pam_response')))

			if replies == nil then
				return PAM_BUF_ERR
			end

			local failed = false

			for i = 0, num_msg - 1 do
				local style = msg[i].msg_style
				local answer = nil

				if style == PAM_PROMPT_ECHO_OFF then
					answer = password
				elseif style == PAM_PROMPT_ECHO_ON then
					answer = user
				elseif style ~= PAM_ERROR_MSG and style ~= PAM_TEXT_INFO then
					failed = true
					break
				end

				if answer ~= nil then
					replies[i].resp = ffi.C.strdup(answer)
					if replies[i].resp == nil then
						failed = true
						break
					end
					replies[i].resp_retcode = 0
				end
			end

			if failed then
				for i = 0, num_msg - 1 do
					ffi.C.free(replies[i].resp)
				end
				ffi.C.free(replies)
				return PAM_CONV_ERR
			end

			resp[0] = replies
			return PAM_SUCCESS
		end)
end

-- A JIT-compiled FFI call that re-enters Lua via a callback can panic the VM.
jit.off(new_conv, true)

local M = {}

--- Authenticates the current user against PAM.
-- @param password string Password typed on the lockscreen.
-- @return boolean True when authentication and the account check succeed.
-- @return string|nil Error text when the failure is not a wrong password.
function M.authenticate(password)
	if libpam == nil then
		return false, 'libpam cannot be loaded'
	end

	if password == nil or #password == 0 then
		return false
	end

	local user = current_user()
	if user == nil then
		return false, 'Cannot determine the current user'
	end

	local pamh = ffi.new('pam_handle_t *[1]')
	active_conv = new_conv(user, password)

	local call_ok, ok, err = pcall(function()
		local conv = ffi.new('struct pam_conv')
		conv.conv = active_conv

		local ret = libpam.pam_start(SERVICE, user, conv, pamh)
		if ret ~= PAM_SUCCESS then
			return false, 'pam_start failed with status ' .. ret
		end

		local handle = pamh[0]
		ret = libpam.pam_authenticate(handle, 0)

		if ret == PAM_SUCCESS then
			ret = libpam.pam_acct_mgmt(handle, 0)
		end

		local msg = nil
		if ret ~= PAM_SUCCESS and ret ~= PAM_AUTH_ERR then
			local p = libpam.pam_strerror(handle, ret)
			msg = p ~= nil and ffi.string(p) or ('PAM status ' .. ret)
		end

		libpam.pam_end(handle, ret)
		return ret == PAM_SUCCESS, msg
	end)

	active_conv:free()
	active_conv = nil

	if not call_ok then
		-- Errors thrown across the callback boundary unwind here.
		return false, tostring(ok)
	end

	return ok, err
end

-- A JIT-compiled FFI call that re-enters Lua via a callback can panic the VM.
jit.off(M.authenticate, true)

return M
