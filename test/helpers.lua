local t = require("test.testutil")

local M = {}

function M.write_file(path, content)
	local f = io.open(path, "w")

	if f == nil then
		return
	end

	f:write(content)
	f:close()
end

---Writes an executable `name` into `dir` that prints `output` for any
---arguments: a stand-in for an external CLI resolved through `$PATH`.
---@param dir string
---@param name string
---@param output string
---@return string
function M.write_fake_binary(dir, name, output)
	t.mkdir(dir)

	local path = vim.fs.joinpath(dir, name)
	M.write_file(path, "#!/bin/sh\necho " .. output .. "\n")
	vim.uv.fs_chmod(path, 493)

	return path
end

--- @param path string
--- @param content string
--- @param opts vim.SystemOpts?
--- @return vim.SystemCompleted
function M.encrypt_file(path, content, opts)
	local cmd = {
		"memo",
		"encrypt",
		path,
	}

	return vim.system(cmd, vim.tbl_deep_extend("force", { stdin = content }, opts or {})):wait()
end

--- Encrypts with a passphrase instead of a key, the way a symmetric note on
--- disk is.
--- @param path string
--- @param content string
--- @param passphrase string
--- @return vim.SystemCompleted
function M.encrypt_symmetric_file(path, content, passphrase)
	local cmd = {
		"gpg",
		"--batch",
		"--quiet",
		"--yes",
		"--armor",
		"-z",
		"0",
		"--compress-algo",
		"none",
		"--cipher-algo",
		"AES256",
		"--pinentry-mode=loopback",
		"--passphrase",
		passphrase,
		"--symmetric",
		"-o",
		path,
	}

	return vim.system(cmd, { stdin = content }):wait()
end

--- Whether a file on disk is encrypted with a passphrase rather than a key.
--- @param path string
--- @return boolean
function M.is_symmetric_file(path)
	local cmd = { "gpg", "--list-packets", "--batch", "--no-tty", path }
	local result = vim.system(cmd):wait()
	local packets = (result.stdout or "") .. (result.stderr or "")

	return packets:find("symkey enc packet", 1, true) ~= nil
end

--- Decrypts a symmetric file with a passphrase.
--- @param path string
--- @param passphrase string
--- @return vim.SystemCompleted
function M.decrypt_symmetric_file(path, passphrase)
	local cmd = {
		"gpg",
		"--batch",
		"--quiet",
		"--yes",
		"--pinentry-mode=loopback",
		"--passphrase",
		passphrase,
		"--decrypt",
		path,
	}

	return vim.system(cmd):wait()
end

--- @param path string
--- @return vim.SystemCompleted
function M.decrypt_file(path)
	local cmd = {
		"memo",
		"decrypt",
		path,
	}

	return vim.system(cmd):wait()
end

local function determine_gen_key_string(keyid, passphrase)
	local lines = {}

	if not passphrase or passphrase == "" then
		table.insert(lines, "%no-protection")
	end

	table.insert(lines, "Key-Type: RSA")
	table.insert(lines, "Key-Length: 3072")
	table.insert(lines, "Name-Real: Mock Test Key")
	table.insert(lines, "Name-Email: " .. keyid)
	table.insert(lines, "Expire-Date: 0")

	if passphrase and passphrase ~= "" then
		table.insert(lines, "Passphrase: " .. passphrase)
	end

	table.insert(lines, "%commit")

	return table.concat(lines, "\n")
end

function M.create_gpg_key(keyid, passphrase)
	local existing = vim.system({ "gpg", "--with-colons", "--list-secret-keys", keyid }, { text = true }):wait()

	if existing.code == 0 and existing.stdout then
		local key = existing.stdout:match("\nfpr:::::::::([%w%d]+):")
		return key and key:sub(-16)
	end

	local batch_content = determine_gen_key_string(keyid, passphrase)
	local batch_file = vim.fn.tempname()

	vim.fn.writefile(vim.split(batch_content, "\n"), batch_file)

	local obj = vim.system({
		"gpg",
		"--batch",
		"--status-fd",
		"1",
		"--pinentry-mode",
		"loopback",
		"--gen-key",
		batch_file,
	}, { text = true }):wait()

	if obj.code ~= 0 then
		print("GPG Error: " .. (obj.stderr or "Unknown error"))
		return
	end

	os.remove(batch_file)

	if obj.stdout then
		local fingerprint = obj.stdout:match("KEY_CREATED [^ ]+ ([%w%d]+)")
		if fingerprint then
			return fingerprint:sub(-16) -- Returns the 16-char Long ID (e.g., DC66CDB28DC727BC)
		end
	end
end

--- Resolves the full fingerprint of a key. Batch mode only deletes by
--- fingerprint, not by key ID, so the full one is needed to delete a key.
--- @param keyid string
--- @return string?
local function gpg_fingerprint(keyid)
	local listed = vim.system({ "gpg", "--with-colons", "--list-secret-keys", keyid }, { text = true }):wait()

	return (listed.stdout or ""):match("fpr:::::::::([%w]+):")
end

--- Deletes a key and its public half, leaving the keyring without it.
--- @param keyid string
--- @return vim.SystemCompleted
function M.delete_gpg_key(keyid)
	return vim.system({ "gpg", "--batch", "--yes", "--delete-secret-and-public-key", gpg_fingerprint(keyid) }):wait()
end

--- Deletes only the secret half of a key. The public half stays, so the key is
--- still a valid recipient even though nothing can read what is encrypted to it.
--- @param keyid string
--- @return vim.SystemCompleted
function M.delete_gpg_secret_key(keyid)
	return vim.system({ "gpg", "--batch", "--yes", "--delete-secret-keys", gpg_fingerprint(keyid) }):wait()
end

function M.cache_gpg_password(password)
	local cmd = {
		"gpg",
		"--batch",
		"--yes",
		"--no-tty",
		"--pinentry-mode=loopback",
		"--passphrase",
		password,
		"--sign",
	}

	return vim.system(cmd):wait()
end

--- Stops the daemons gpg started for the test homedir, keyboxd included. It has
--- to happen before the homedir goes away: gpgconf finds a running agent through
--- its socket, which lives in there.
function M.kill_gpg_agent()
	local cmd = {
		"gpgconf",
		"--kill",
		"all",
	}

	return vim.system(cmd):wait()
end

--- Directory the test env is rooted at.
local TEST_HOME = t.tmpname(false)

-- The runner executes every suite in one process, so restore the environment
-- after the isolated GPG home is removed.
local ORIGINAL_ENV = {
	HOME = vim.env.HOME,
	GNUPGHOME = vim.env.GNUPGHOME,
	NOTES_DIR = vim.env.NOTES_DIR,
	SCRATCH_DIR = vim.env.SCRATCH_DIR,
}

--- @return string
local function test_home()
	return vim.fn.resolve(TEST_HOME)
end

-- Exported for tests that build extra fixtures inside the same home.
M.test_home = test_home

function M.setup_test_env()
	local home = test_home()
	local notes_dir = home .. "/notes"
	local scratch_dir = vim.fs.joinpath(vim.fn.stdpath("data") --[[@as string]], "memo-scratch")

	vim.env.HOME = home
	vim.env.GNUPGHOME = home .. "/.gnupg"
	vim.env.NOTES_DIR = notes_dir
	vim.env.SCRATCH_DIR = scratch_dir

	t.mkdir(home)
	t.mkdir(notes_dir)
	t.mkdir(scratch_dir)
	local gpg_home = home .. "/.gnupg"
	t.mkdir(gpg_home)
	assert(vim.uv.fs_chmod(gpg_home, 448)) -- 0700
end

function M.cleanup_test_env()
	M.kill_gpg_agent()
	vim.fn.delete(test_home(), "rf")
	for name, value in pairs(ORIGINAL_ENV) do
		vim.env[name] = value
	end
end

--- @param notes_dir string
function M.register_autocmds(notes_dir)
	vim.g.memo_notes_dir = notes_dir
	require("plugin.memo")
end

--- Starts a fresh test session with this repository on 'runtimepath'.
--- @param n { clear: fun(opts: test.session.Opts): test.Session }
--- @param args? string[] Extra Nvim arguments.
function M.restart(n, args)
	local cmd = { "--cmd", "let &rtp.=','.getcwd()" }

	if args then
		vim.list_extend(cmd, args)
	end

	-- The native harness starts with plugins disabled; source the entrypoint
	-- like a normal startup would.
	vim.list_extend(cmd, { "--cmd", "runtime plugin/memo.lua" })

	n.clear({ args = cmd })
end

--- Track autocmd events in the test session.
--- @param n { exec_lua: fun(code: string|function, ...: any): any }
--- @param events string[] The events to track (e.g., {"BufReadPre", "BufReadPost"})
--- @param pattern? string The autocmd pattern (default: "*")
function M.track_autocmds(n, events, pattern)
	n.exec_lua(function(evts, pat)
		rawset(_G, "autocmd_events", {})
		vim.api.nvim_create_autocmd(evts, {
			pattern = pat or "*",
			callback = function(args)
				table.insert(_G.autocmd_events, args.event)
			end,
		})
	end, events, pattern)
end

--- Recorded autocmd events, in firing order.
--- @param n { exec_lua: fun(code: string|function, ...: any): any }
--- @return string[]
function M.autocmd_events(n)
	return n.exec_lua(function()
		return _G.autocmd_events
	end)
end

return M
