local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, after_each, setup, teardown =
	t.describe, t.it, t.before_each, t.after_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok

describe("gpg", function()
	before_each(function()
		helpers.setup_test_env()

		helpers.restart(n)
	end)

	after_each(function()
		helpers.cleanup_test_env()
		helpers.kill_gpg_agent()
	end)

	it("correctly prompts for the password of the default key without target_path", function()
		local password = "testpassword"
		helpers.create_gpg_key("mock-password@example.com", password)

		local result = n.exec_lua(function(...)
			local password_arg = ...
			local gpg = require("memo.gpg")

			gpg.prompt_passphrase = function()
				return password_arg
			end

			return require("memo.gpg").unlock_key()
		end, password)

		ok(result)
	end)

	it("does not cache password when its wrong", function()
		local password = "testpassword"
		local keyid = "mock-wrong-password@example.com"
		helpers.create_gpg_key(keyid, password)

		local result = n.exec_lua(function(...)
			local password_arg = ...
			local gpg = require("memo.gpg")

			gpg.prompt_passphrase = function()
				return password_arg
			end

			local ok_arg, fail = require("memo.gpg").unlock_key()

			return { ok = ok_arg, fail = fail }
		end, "wrong-password")

		eq(nil, result.ok)
		eq("GPG: incorrect passphrase", result.fail)
		eq("", n.exec_capture("messages"))
	end)

	it("gets correct gpg key from encrypted file", function()
		local encrypted = "/tmp/plain.txt.gpg"
		local key_id = helpers.create_gpg_key("mock@example.com")

		helpers.encrypt_file(encrypted, "Hello world!")

		local result = n.exec_lua("return require('memo.gpg').get_file_key_ids(...)", encrypted)

		eq({ key_id }, result)
	end)

	it("gets the key encryption mode from an encrypted file", function()
		local encrypted = "/tmp/gpg_encryption_mode_key.txt.gpg"
		helpers.create_gpg_key("mode-key@example.com")
		helpers.encrypt_file(encrypted, "key encrypted")

		eq("key", n.exec_lua("return require('memo.gpg').get_encryption_mode(...)", encrypted))
	end)

	it("gets the passphrase encryption mode from a symmetric file", function()
		local encrypted = "/tmp/gpg_encryption_mode_passphrase.txt.gpg"
		helpers.encrypt_symmetric_file(encrypted, "passphrase encrypted", "mode-pass")

		eq("passphrase", n.exec_lua("return require('memo.gpg').get_encryption_mode(...)", encrypted))
	end)

	it("does not get key from file when its not encrypted", function()
		local encrypted = "/tmp/plain.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.write_file(encrypted, "Hello World")
		local result = n.exec_lua("return require('memo.gpg').get_file_key_ids(...)", encrypted)

		eq({}, result)
	end)

	it("detects multiple key IDs in a single encrypted file", function()
		local encrypted = "/tmp/multi.txt.gpg"

		local key1 = "user1@example.com"
		local key2 = "user2@example.com"

		local id1 = helpers.create_gpg_key(key1, "pass1")
		local id2 = helpers.create_gpg_key(key2, "pass2")

		helpers.encrypt_file(encrypted, "Hello world!", { env = { GPG_RECIPIENTS = key1 .. "," .. key2 } })

		local result = n.exec_lua("return require('memo.gpg').get_file_key_ids(...)", encrypted)

		-- Sort to ensure order
		table.sort(result)
		local expected = { id1, id2 }
		table.sort(expected)

		eq(expected, result)
	end)

	it("selects the correct secret key from a list of recipients", function()
		local encrypted = "/tmp/mixed.txt.gpg"
		local password = "mypass"
		local my_id = helpers.create_gpg_key("me@example.com", password)
		local foreign_id = helpers.create_gpg_key("foreign@example.com", "foreign-pass")

		-- Both are recipients, but only mine has a secret key to read it with,
		-- so the foreign one has to be skipped.
		helpers.delete_gpg_secret_key(assert(foreign_id))

		helpers.encrypt_file(encrypted, "Hello world!", {
			env = { GPG_RECIPIENTS = "me@example.com,foreign@example.com" },
		})

		-- It should prompt for my_id, NOT foreign_id
		local result_id = n.exec_lua(function(...)
			local password_arg, encrypted_arg = ...
			local captured_prompt = ""

			require("memo.gpg").prompt_passphrase = function(label)
				captured_prompt = label
				return password_arg
			end

			require("memo.gpg").unlock_key(encrypted_arg)
			return captured_prompt
		end, password, encrypted)

		eq("Mock Test Key <me@example.com> (" .. my_id .. ")", result_id)
		-- Picking the wrong key would have failed to cache its passphrase.
		eq("", n.exec_capture("messages"))
	end)

	it("aborts execution when the key cannot be unlocked", function()
		local encrypted = "/tmp/gpg_abort.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = n.exec_lua(function(...)
			local encrypted_arg = ...
			require("memo.gpg").unlock_key = function()
				return false
			end

			return require("memo.gpg").decrypt(encrypted_arg)
		end, encrypted)

		eq(nil, result)
	end)

	it("decrypts a key note once the key is unlocked", function()
		local encrypted = "/tmp/gpg_key_note.txt.gpg"
		local password = "key-pass"
		helpers.create_gpg_key("mock@example.com", password)
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = n.exec_lua(function(...)
			local password_arg, encrypted_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return password_arg
			end

			return assert(require("memo.gpg").decrypt(encrypted_arg)):wait()
		end, password, encrypted)

		eq(0, assert(result).code)
		eq("Hello world!", vim.trim(result.stdout or ""))
		eq("", n.exec_capture("messages"))
	end)

	it("does not decrypt a note encrypted to another key", function()
		local encrypted = "/tmp/gpg_other_key.txt.gpg"
		local other_password = "other-key-pass"

		local note_key = helpers.create_gpg_key("note-key@example.com", "note-key-pass")
		helpers.create_gpg_key("other-key@example.com", other_password)

		helpers.encrypt_file(encrypted, "Hello world!", { env = { GPG_RECIPIENTS = "note-key@example.com" } })

		-- The note is only readable with its own key, so deleting it leaves the other key in the keyring.
		helpers.delete_gpg_key(assert(note_key))

		local result = n.exec_lua(function(...)
			local password, encrypted_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return password
			end

			return assert(require("memo.gpg").decrypt(encrypted_arg)):wait()
		end, other_password, encrypted)

		ok(assert(result).code ~= 0)
		eq(nil, (result.stdout or ""):find("Hello world!", 1, true))
		-- The failure arrives on stderr; gpg leaves the reporting to callers.
		ok(result.stderr:find("No secret key", 1, true) ~= nil)
		eq("", n.exec_capture("messages"))
	end)

	it("returns the failing result without notifying; callers own error reporting", function()
		local encrypted = "/tmp/gpg_corrupt.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.write_file(encrypted, "not a note")

		local result = n.exec_lua(function(...)
			local encrypted_arg = ...
			require("memo.gpg").unlock_key = function()
				return true
			end

			return assert(require("memo.gpg").decrypt(encrypted_arg)):wait()
		end, encrypted)

		ok(assert(result).code ~= 0)

		eq("", n.exec_capture("messages"))
	end)

	it("surfaces a missing executable instead of waiting forever", function()
		local result = n.exec_lua(function(...)
			local path = ...
			local memo_dir = vim.fn.fnamemodify(vim.fn.exepath("memo"), ":h")
			local kept = vim.tbl_filter(function(entry)
				return entry ~= memo_dir
			end, vim.split(assert(vim.env.PATH), ":", { trimempty = true }))

			vim.env.PATH = table.concat(kept, ":")

			local ok_arg, err = pcall(function()
				return require("memo.gpg").encrypt(path, { "Hello world!" })
			end)

			return { ok = ok_arg, err = tostring(err) }
		end, "/tmp/gpg_missing_memo.md.gpg")

		ok(not result.ok)
		ok(result.err:find("memo", 1, true) ~= nil)
		eq(0, vim.fn.filereadable("/tmp/gpg_missing_memo.md.gpg"))
	end)

	it("clears a cached passphrase when asynchronous decryption cannot start", function()
		local encrypted = "/tmp/gpg_missing_memo_decrypt.gpg"
		local passphrase = "sym-pass"
		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = n.exec_lua(function(...)
			local encrypted_arg, passphrase_arg = ...
			local memo_dir = vim.fn.fnamemodify(vim.fn.exepath("memo"), ":h")
			local kept = vim.tbl_filter(function(entry)
				return entry ~= memo_dir
			end, vim.split(assert(vim.env.PATH), ":", { trimempty = true }))

			vim.env.PATH = table.concat(kept, ":")
			local bufnr = vim.api.nvim_create_buf(true, false)
			vim.b[bufnr].memo_symmetric_passphrase = passphrase_arg

			local called, callback_result = false, nil
			local task = require("memo.gpg").decrypt(encrypted_arg, bufnr, nil, function(result_arg)
				called = true
				callback_result = result_arg
			end)

			local completed = task and task:wait()
			vim.wait(1000, function()
				return vim.b[bufnr].memo_symmetric_passphrase == nil
			end)

			return {
				task_nil = task == nil,
				completed_code = completed and completed.code,
				called = called,
				callback_code = callback_result and callback_result.code,
				cached_passphrase = vim.b[bufnr].memo_symmetric_passphrase,
			}
		end, encrypted, passphrase)

		ok(not result.task_nil)
		eq(127, result.completed_code)
		ok(result.called)
		eq(127, result.callback_code)
		eq(nil, result.cached_passphrase)
	end)

	it("returns a GPG startup error when packet inspection cannot start", function()
		local encrypted = "/tmp/gpg_missing_gpg_decrypt.gpg"
		helpers.create_gpg_key("missing-gpg@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = n.exec_lua(function(...)
			local encrypted_arg = ...
			-- An empty PATH reliably makes the executable unavailable, including
			-- when /bin and /usr/bin are separate PATH entries.
			vim.env.PATH = ""
			local task, err = require("memo.gpg").decrypt(encrypted_arg)
			return { task_nil = task == nil, err = err }
		end, encrypted)

		ok(result.task_nil)
		ok(result.err:find("gpg", 1, true) ~= nil)
	end)

	it("hands the passphrase of a passphrase note to memo on stdin", function()
		local encrypted = "/tmp/gpg_symmetric.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = n.exec_lua(function(...)
			local passphrase_arg, encrypted_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			return assert(require("memo.gpg").decrypt(encrypted_arg)):wait()
		end, passphrase, encrypted)

		eq(0, assert(result).code)
		eq("Hello world!", vim.trim(result.stdout or ""))
	end)

	it("prompts for the passphrase of a passphrase note by file name", function()
		local encrypted = "/tmp/gpg_symmetric_label.txt.gpg"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", "sym-pass")

		local label = n.exec_lua(function(...)
			local encrypted_arg = ...
			local prompted = nil

			require("memo.gpg").prompt_passphrase = function(l)
				prompted = l
				return l
			end

			assert(require("memo.gpg").decrypt(encrypted_arg)):wait()

			return prompted
		end, encrypted)

		eq("note gpg_symmetric_label.txt.gpg (symmetric)", label)
	end)

	it("encrypts a key note without prompting for anything", function()
		local note = "/tmp/gpg_encrypt_key.txt.gpg"
		helpers.create_gpg_key("mock@example.com")

		local result = n.exec_lua(function(...)
			local note_arg = ...
			local prompts = 0

			require("memo.gpg").prompt_passphrase = function()
				prompts = prompts + 1
				return ""
			end

			return { prompts = prompts, code = assert(require("memo.gpg").encrypt(note_arg, { "Hello world!" })).code }
		end, note)

		eq({ prompts = 0, code = 0 }, result)

		local decrypted = helpers.decrypt_file(note)
		eq("Hello world!", vim.trim(decrypted.stdout or ""))
	end)

	it("encrypts a passphrase note with a passphrase", function()
		local note = "/tmp/gpg_encrypt_symmetric.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = n.exec_lua(function(...)
			local passphrase_arg, note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			return { code = assert(require("memo.gpg").encrypt(note_arg, { "Hello world!" })).code }
		end, passphrase, note)

		eq(0, assert(result).code)
		ok(helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		eq("Hello world!", vim.trim(decrypted.stdout or ""))
	end)

	it("keeps every note line when the passphrase shares stdin", function()
		local note = "/tmp/gpg_encrypt_symmetric_lines.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = n.exec_lua(function(...)
			local passphrase_arg, note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			local encrypted = require("memo.gpg").encrypt(note_arg, { "Line 1", "Line 2", "Line 3" })
			assert(encrypted)
			return { code = encrypted.code }
		end, passphrase, note)

		eq(0, assert(result).code)
		ok(helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		eq("Line 1\nLine 2\nLine 3", vim.trim(decrypted.stdout or ""))
	end)

	it("encrypts to the passphrase of a new note when the passphrase mode is configured", function()
		local note = "/tmp/gpg_encrypt_new_symmetric.txt.gpg"
		local passphrase = "sym-pass"

		local result = n.exec_lua(function(...)
			local passphrase_arg, note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			return {
				code = assert(require("memo.gpg").encrypt(note_arg, { "Hello world!" }, { mode = "passphrase" })).code,
			}
		end, passphrase, note)

		eq(0, assert(result).code)
		ok(helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		eq("Hello world!", vim.trim(decrypted.stdout or ""))
	end)

	it("encrypts to the key of a note that does not exist yet by default", function()
		local note = "/tmp/gpg_encrypt_new_key.txt.gpg"
		helpers.create_gpg_key("mock@example.com")

		local result = n.exec_lua(function(...)
			local note_arg = ...
			local prompts = 0

			require("memo.gpg").prompt_passphrase = function()
				prompts = prompts + 1
				return ""
			end

			return { prompts = prompts, code = assert(require("memo.gpg").encrypt(note_arg, { "Hello world!" })).code }
		end, note)

		eq({ prompts = 0, code = 0 }, result)
		ok(not helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_file(note)
		eq("Hello world!", vim.trim(decrypted.stdout or ""))
	end)

	it("keeps an existing key note on the key even when the passphrase mode is configured", function()
		local note = "/tmp/gpg_keep_key.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(note, "Line 1\n")

		local result = n.exec_lua(function(...)
			local note_arg = ...
			return {
				code = assert(require("memo.gpg").encrypt(note_arg, { "Hello world!" }, { mode = "passphrase" })).code,
			}
		end, note)

		eq(0, assert(result).code)
		ok(not helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_file(note)
		eq(0, decrypted.code)
		ok(assert(decrypted.stdout):find("Hello world!") ~= nil)
	end)

	it("keeps an existing passphrase note on the passphrase even when the key mode is configured", function()
		local note = "/tmp/gpg_keep_sym.txt.gpg"
		local passphrase = "sym-pass"
		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = n.exec_lua(function(...)
			local passphrase_arg, note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			return { code = assert(require("memo.gpg").encrypt(note_arg, { "Hello world!" }, { mode = "key" })).code }
		end, passphrase, note)

		eq(0, assert(result).code)
		ok(helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		eq(0, decrypted.code)
		ok(assert(decrypted.stdout):find("Hello world!") ~= nil)
	end)

	it("writes nothing when the passphrase of a new passphrase note is dismissed", function()
		local note = "/tmp/gpg_encrypt_new_dismissed.txt.gpg"

		local result = n.exec_lua(function(...)
			local note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return ""
			end

			local written = require("memo.gpg").encrypt(note_arg, { "Hello world!" }, { mode = "passphrase" })

			return { nil_result = written == nil }
		end, note)

		-- A dismissed prompt is a cancellation: no result object.
		eq({ nil_result = true }, result)
		eq(0, vim.fn.filereadable(note))
	end)

	it("writes nothing when the passphrase of a passphrase note is dismissed", function()
		local note = "/tmp/gpg_encrypt_dismissed.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = n.exec_lua(function(...)
			local note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return ""
			end

			local written = require("memo.gpg").encrypt(note_arg, { "Hello world!" })

			return { nil_result = written == nil }
		end, note)

		eq({ nil_result = true }, result)

		-- The note keeps what it held instead of becoming an empty or broken one.
		local kept = helpers.decrypt_symmetric_file(note, passphrase)
		eq("Line 1", vim.trim(kept.stdout or ""))
	end)

	it("writes nothing when the confirmation of a new passphrase note does not match", function()
		local note = "/tmp/gpg_encrypt_new_mismatch.txt.gpg"

		local result = n.exec_lua(function(...)
			local note_arg = ...
			local answers = { "first answer", "second answer" }
			local prompts = 0

			require("memo.gpg").prompt_passphrase = function()
				prompts = prompts + 1
				return answers[prompts]
			end

			local written, fail = require("memo.gpg").encrypt(note_arg, { "Hello world!" }, { mode = "passphrase" })

			return { prompts = prompts, nil_result = written == nil, reason = fail or false }
		end, note)

		-- A mismatch runs no command, yet is a failure the caller reports.
		eq(2, result.prompts)
		ok(result.nil_result)
		ok(result.reason:find("passphrases do not match", 1, true) ~= nil)
		eq(0, vim.fn.filereadable(note))
	end)

	it("keeps the passphrase out of the command it hands it over in", function()
		local encrypted = "/tmp/gpg_symmetric_argv.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = n.exec_lua(function(...)
			local passphrase_arg, encrypted_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			local seen
			local written = ""
			local system = vim.system
			vim.system = function(cmd, opts, on_exit)
				---@type vim.SystemObj
				local obj = system(cmd, opts, on_exit)

				-- Pick the call that hands the passphrase to memo, not the gpg calls
				-- detecting the passphrase note, and record what reaches its stdin.
				if vim.tbl_contains(cmd, "memo") then
					local write = obj.write
					obj.write = function(...)
						local _, data = ...
						if type(data) == "table" then
							written = written .. table.concat(data, "\n") .. "\n"
						elseif data then
							written = written .. data
						end
						return write(obj, data)
					end
					seen = { cmd = cmd, env = opts and opts.env, stdin = opts and opts.stdin }
				end

				return obj
			end

			assert(require("memo.gpg").decrypt(encrypted_arg)):wait()

			return {
				cmd = seen and seen.cmd or {},
				env = seen and seen.env or nil,
				stdin = seen and seen.stdin or nil,
				written = written,
			}
		end, passphrase, encrypted)

		eq({ "memo", "decrypt", encrypted, "--passphrase-fd", "0" }, result.cmd)
		-- The passphrase has to travel on stdin, not in the arguments or the
		-- environment.
		ok(not vim.tbl_contains(result.cmd, passphrase))
		eq(nil, result.env)
		ok(result.stdin)
		eq(passphrase .. "\n", result.written)
	end)

	it("keeps the passphrase of an encrypted note out of the command", function()
		local note = "/tmp/gpg_symmetric_encrypt_argv.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = n.exec_lua(function(...)
			local passphrase_arg, note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			local seen
			local written = ""
			local system = vim.system
			vim.system = function(cmd, opts, on_exit)
				---@type vim.SystemObj
				local obj = system(cmd, opts, on_exit)

				if vim.tbl_contains(cmd, "memo") then
					local write = obj.write
					obj.write = function(...)
						local _, data = ...
						if type(data) == "table" then
							written = written .. table.concat(data, "\n") .. "\n"
						elseif data then
							written = written .. data
						end
						return write(obj, data)
					end
					seen = { cmd = cmd, env = opts and opts.env, stdin = opts and opts.stdin }
				end

				return obj
			end

			require("memo.gpg").encrypt(note_arg, { "Hello world!" })

			return { seen = seen, written = written }
		end, passphrase, note)

		eq({ "memo", "encrypt", "--symmetric", note, "--passphrase-fd", "0" }, result.seen.cmd)
		ok(not vim.tbl_contains(result.seen.cmd, passphrase))
		eq(nil, result.seen.env)
		ok(result.seen.stdin)
		eq(passphrase .. "\nHello world!\n", result.written)
	end)

	it("keeps the caller's options when it hands the passphrase over", function()
		local encrypted = "/tmp/gpg_symmetric_opts.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = n.exec_lua(function(...)
			local passphrase_arg, encrypted_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			-- A stdout handler the caller owns only runs if its options reach memo.
			local seen = ""
			local opts = {
				stdout = function(_, data)
					seen = seen .. (data or "")
					return true
				end,
			}

			local obj = assert(require("memo.gpg").decrypt(encrypted_arg, nil, opts)):wait()

			return { code = assert(obj).code, seen = seen }
		end, passphrase, encrypted)

		eq(0, assert(result).code)
		eq("Hello world!", vim.trim(result.seen))
		eq("", n.exec_capture("messages"))
	end)

	it("reports the result through the callback when given one", function()
		local encrypted = "/tmp/gpg_callback.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		n.exec_lua(function(...)
			local encrypted_arg = ...
			rawset(_G, "called_with", nil)

			require("memo.gpg").decrypt(encrypted_arg, nil, {}, function(obj)
				rawset(_G, "called_with", assert(obj).code)
			end)
		end, encrypted)

		t.retry(nil, 5000, function()
			ok(n.exec_lua("return _G.called_with ~= nil") == true)
		end)

		eq(0, n.exec_lua("return _G.called_with"))
	end)

	it("runs decrypts with a default timeout that a caller can override", function()
		local result = n.exec_lua(function(...)
			local gpg = require("memo.gpg")
			local seen
			local original = vim.system
			vim.system = function(_, opts, on_exit)
				seen = opts
				local result_arg = { code = 0, stdout = "", stderr = "", signal = 0 }

				if on_exit then
					on_exit(result_arg)
				end

				return {
					wait = function()
						return result_arg
					end,
					close = function() end,
				}
			end

			gpg.decrypt("whatever.gpg")
			local default = seen and seen.timeout

			gpg.decrypt("whatever.gpg", nil, { timeout = 1234 })
			local explicit = seen and seen.timeout

			vim.system = original
			return { default = default, explicit = explicit }
		end)

		eq(30000, result.default)
		eq(1234, result.explicit)
	end)

	it("kills a decrypt that outlives the timeout", function()
		local encrypted = "/tmp/gpg_timeout.txt.gpg"
		helpers.create_gpg_key("timeout@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		-- A `memo` that hangs, so the decrypt outlives the timeout. `exec` keeps
		-- the sleeping process the one vim.system kills.
		local fake_dir = vim.fn.tempname()
		vim.fn.mkdir(fake_dir, "p")
		helpers.write_file(fake_dir .. "/memo", "#!/bin/sh\nexec sleep 10\n")
		vim.fn.system({ "chmod", "+x", fake_dir .. "/memo" })

		n.exec_lua(function(...)
			local encrypted_arg, fake_dir_arg = ...
			rawset(_G, "result", nil)
			-- The timeout is under test, so skip the key unlock path.
			require("memo.gpg").unlock_key = function()
				return true
			end
			vim.env.PATH = fake_dir_arg .. ":" .. vim.env.PATH
			require("memo.gpg").decrypt(encrypted_arg, nil, { timeout = 300 }, function(obj)
				rawset(_G, "result", obj)
			end)
		end, encrypted, fake_dir)

		t.retry(nil, 6000, function()
			ok(n.exec_lua("return _G.result ~= nil") == true)
		end)

		eq(124, n.exec_lua("return _G.result.code"))
	end)

	it("cancels a decrypt when its task is closed", function()
		local encrypted = "/tmp/gpg_cancel.txt.gpg"
		helpers.create_gpg_key("cancel@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local fake_dir = vim.fn.tempname()
		vim.fn.mkdir(fake_dir, "p")
		helpers.write_file(fake_dir .. "/memo", "#!/bin/sh\nexec sleep 10\n")
		vim.fn.system({ "chmod", "+x", fake_dir .. "/memo" })

		n.exec_lua(function(...)
			local encrypted_arg, fake_dir_arg = ...
			rawset(_G, "cancelled", false)
			require("memo.gpg").unlock_key = function()
				return true
			end
			vim.env.PATH = fake_dir_arg .. ":" .. vim.env.PATH

			local task = require("memo.gpg").decrypt(encrypted_arg)
			assert(task):close(function()
				rawset(_G, "cancelled", true)
			end)
		end, encrypted, fake_dir)

		t.retry(nil, 6000, function()
			ok(n.exec_lua("return _G.cancelled") == true)
		end)
	end)

	it("prompts once for a passphrase and keeps it in the buffer", function()
		local encrypted = "/tmp/gpg_symmetric_cache.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = n.exec_lua(function(...)
			local passphrase_arg, encrypted_arg = ...
			local prompts = 0

			require("memo.gpg").prompt_passphrase = function()
				prompts = prompts + 1
				return passphrase_arg
			end

			local bufnr = vim.api.nvim_create_buf(true, false)

			-- The second read takes the passphrase the first one left in the buffer.
			local first = assert(require("memo.gpg").decrypt(encrypted_arg, bufnr)):wait()
			local second = assert(require("memo.gpg").decrypt(encrypted_arg, bufnr)):wait()

			return {
				prompts = prompts,
				cached = vim.b[bufnr].memo_symmetric_passphrase,
				codes = { assert(first).code, assert(second).code },
			}
		end, passphrase, encrypted)

		eq({ prompts = 1, cached = passphrase, codes = { 0, 0 } }, result)
	end)

	it("prompts again after a failed decrypt instead of reusing the wrong passphrase", function()
		local encrypted = "/tmp/gpg_symmetric_retry.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		n.exec_lua(function(...)
			local passphrase_arg, encrypted_arg = ...
			rawset(_G, "encrypted", encrypted_arg)
			rawset(_G, "prompts", 0)
			rawset(_G, "bufnr", vim.api.nvim_create_buf(true, false))

			require("memo.gpg").prompt_passphrase = function()
				rawset(_G, "prompts", _G.prompts + 1)
				-- Wrong on the first attempt, correct on the retry.
				return _G.prompts == 1 and "wrong-pass" or passphrase_arg
			end

			rawset(_G, "first", assert(require("memo.gpg").decrypt(encrypted_arg, _G.bufnr)):wait())
		end, passphrase, encrypted)

		eq(1, n.exec_lua("return _G.assert(first).code"))

		-- Process the child Neovim's scheduled cleanup before retrying.
		n.exec_lua(function(...)
			assert(
				vim.wait(1000, function()
					return vim.b[_G.bufnr].memo_symmetric_passphrase == nil
				end),
				"passphrase was not cleared after failed decrypt"
			)
		end)

		n.exec_lua("_G.second = require('memo.gpg').decrypt(_G.encrypted, _G.bufnr):wait()")

		eq({
			prompts = 2,
			codes = { 1, 0 },
		}, {
			prompts = n.exec_lua("return _G.prompts"),
			codes = { n.exec_lua("return _G.assert(first).code"), n.exec_lua("return _G.assert(second).code") },
		})
	end)

	it("keeps nothing in the buffer when the passphrase prompt is dismissed", function()
		local encrypted = "/tmp/gpg_symmetric_dismissed.txt.gpg"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", "sym-pass")

		local result = n.exec_lua(function(...)
			local encrypted_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return ""
			end

			local bufnr = vim.api.nvim_create_buf(true, false)

			return {
				is_nil = require("memo.gpg").decrypt(encrypted_arg, bufnr) == nil,
				cached = vim.b[bufnr].memo_symmetric_passphrase ~= nil,
			}
		end, encrypted)

		eq({ is_nil = true, cached = false }, result)
	end)

	it("encrypts a new note with the passphrase mode", function()
		local note = "/tmp/gpg_encrypt_mode_passphrase.txt.gpg"
		local passphrase = "sym-pass"

		local result = n.exec_lua(function(...)
			local passphrase_arg, note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			return require("memo.gpg").encrypt(note_arg, { "Hello world!" }, { mode = "passphrase" })
		end, passphrase, note)

		eq(0, assert(result).code)
		ok(helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		eq("Hello world!", vim.trim(decrypted.stdout or ""))
	end)

	it("encrypts a new note with the key mode", function()
		local note = "/tmp/gpg_encrypt_mode_key.txt.gpg"
		helpers.create_gpg_key("mock@example.com")

		local result = n.exec_lua(function(...)
			local note_arg = ...
			local prompts = 0

			require("memo.gpg").prompt_passphrase = function()
				prompts = prompts + 1
				return ""
			end

			local encrypted = require("memo.gpg").encrypt(note_arg, { "Hello world!" }, { mode = "key" })

			return { code = assert(encrypted).code, prompts = prompts }
		end, note)

		eq(0, assert(result).code)
		eq(0, result.prompts)
		ok(not helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_file(note)
		eq("Hello world!", vim.trim(decrypted.stdout or ""))
	end)

	it("uses the requested key mode when replacing a passphrase note", function()
		local note = "/tmp/gpg_force_key_mode.txt.gpg"
		local passphrase = "sym-pass"
		helpers.create_gpg_key("mock@example.com")

		helpers.encrypt_symmetric_file(note, "Hello world!", passphrase)
		local result = n.exec_lua(function(...)
			local note_arg = ...
			return require("memo.gpg").encrypt(note_arg, { "Rewritten" }, { mode = "key", force_mode = true })
		end, note)

		eq(0, assert(result).code)
		ok(not helpers.is_symmetric_file(note))
		eq("Rewritten", vim.trim(helpers.decrypt_file(note).stdout or ""))
	end)

	it("keeps an existing passphrase note symmetric when a key mode", function()
		local note = "/tmp/gpg_encrypt_existing_symmetric.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Hello world!", passphrase)

		local result = n.exec_lua(function(...)
			local passphrase_arg, note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			return require("memo.gpg").encrypt(note_arg, { "Rewritten" }, { mode = "key" })
		end, passphrase, note)

		eq(0, assert(result).code)
		ok(helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		eq("Rewritten", vim.trim(decrypted.stdout or ""))
	end)

	it("keeps an existing key note key-encrypted when a passphrase mode", function()
		local note = "/tmp/gpg_encrypt_existing_key.txt.gpg"

		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(note, "Hello world!")

		local result = n.exec_lua(function(...)
			local note_arg = ...
			local prompts = 0

			require("memo.gpg").prompt_passphrase = function()
				prompts = prompts + 1
				return "irrelevant"
			end

			local encrypted = require("memo.gpg").encrypt(note_arg, { "Rewritten" }, { mode = "passphrase" })

			return { code = assert(encrypted).code, prompts = prompts }
		end, note)

		eq(0, assert(result).code)
		eq(0, result.prompts)
		ok(not helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_file(note)
		eq("Rewritten", vim.trim(decrypted.stdout or ""))
	end)

	it("keeps the key passphrase out of the command that caches it", function()
		local password = "key-argv-pass"
		helpers.create_gpg_key("mock-argv@example.com", password)

		local result = n.exec_lua(function(...)
			local password_arg = ...
			local seen = {}
			local system = vim.system
			vim.system = function(cmd, opts, on_exit)
				table.insert(seen, { cmd = cmd })
				return system(cmd, opts, on_exit)
			end

			require("memo.gpg").prompt_passphrase = function()
				return password_arg
			end
			local ok_arg = require("memo.gpg").unlock_key()

			return { ok = ok_arg, seen = seen }
		end, password)

		ok(result.ok)

		-- The caching call hands the passphrase over stdin (--passphrase-fd 0),
		-- so it must not appear among the arguments of any gpg invocation.
		local caching = {}
		for _, call in ipairs(result.seen) do
			if vim.tbl_contains(call.cmd, "--passphrase-fd") then
				caching[#caching + 1] = call.cmd
			end
		end

		ok(#caching >= 1)
		for _, cmd in ipairs(caching) do
			ok(not vim.tbl_contains(cmd, password))
			ok(not vim.tbl_contains(cmd, "--passphrase"))
		end
	end)

	it("encrypts a zero-byte existing file with the passphrase mode", function()
		local note = "/tmp/gpg_encrypt_zero_symmetric.txt.gpg"
		local passphrase = "zero-pass"

		helpers.write_file(note, "")

		local result = n.exec_lua(function(...)
			local passphrase_arg, note_arg = ...
			require("memo.gpg").prompt_passphrase = function()
				return passphrase_arg
			end

			local written = require("memo.gpg").encrypt(note_arg, { "Hello world!" }, { mode = "passphrase" })

			return { code = assert(written).code, stderr = assert(written).stderr }
		end, passphrase, note)

		eq(0, assert(result).code)
		ok(helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		eq("Hello world!", vim.trim(decrypted.stdout or ""))
	end)

	it("does not get key IDs from an empty file", function()
		local path = "/tmp/gpg_empty_packets.txt.gpg"
		helpers.write_file(path, "")

		local result = n.exec_lua("return require('memo.gpg').get_file_key_ids(...)", path)

		eq({}, result)
	end)

	it("does not get key IDs from garbage gpg output", function()
		local path = "/tmp/gpg_garbage_packets.txt.gpg"
		helpers.write_file(path, "\0\1 not gpg packets at all")

		local result = n.exec_lua("return require('memo.gpg').get_file_key_ids(...)", path)

		eq({}, result)
	end)

	it("caches the default key unlock and does not probe it again", function()
		helpers.create_gpg_key("mock@example.com")

		local result = n.exec_lua(function(...)
			local gpg = require("memo.gpg")

			local original = vim.system
			local probes = 0
			vim.system = function(cmd, opts, on_exit)
				if type(cmd) == "table" and cmd[1] == "gpg" and vim.tbl_contains(cmd, "--sign") then
					probes = probes + 1
				end
				return original(cmd, opts, on_exit)
			end

			gpg.unlock_key()
			local first = probes
			gpg.unlock_key()
			local second = probes

			vim.system = original
			return { first = first, second = second }
		end)

		-- The first check probes gpg-agent; the second is served from the cache.
		eq(1, result.first)
		eq(1, result.second)
	end)

	it("does not cache a key that stays locked", function()
		local encrypted = "/tmp/gpg_locked.txt.gpg"
		local password = "locked-pass"

		helpers.create_gpg_key("mock@example.com", password)
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = n.exec_lua(function(...)
			local encrypted_arg = ...
			local gpg = require("memo.gpg")

			gpg.prompt_passphrase = function()
				return ""
			end
			local declined = gpg.unlock_key(encrypted_arg)

			local original = vim.system
			local probes = 0
			vim.system = function(cmd, opts, on_exit)
				if
					type(cmd) == "table"
					and cmd[1] == "gpg"
					and vim.tbl_contains(cmd, "--sign")
					and not vim.tbl_contains(cmd, "--passphrase-fd")
				then
					probes = probes + 1
				end
				return original(cmd, opts, on_exit)
			end

			local again = gpg.unlock_key(encrypted_arg)

			vim.system = original
			return { declined = declined, again = again, probes = probes }
		end, encrypted)

		eq(nil, result.declined)
		eq(nil, result.again)
		-- A "no" is never cached, so the second attempt probes the agent again.
		ok(result.probes >= 1)
	end)

	it("marks the key unlocked after its passphrase is accepted", function()
		local encrypted = "/tmp/gpg_mark_unlocked.txt.gpg"
		local password = "mark-pass"

		helpers.create_gpg_key("mock@example.com", password)
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = n.exec_lua(function(...)
			local password_arg, encrypted_arg = ...
			local gpg = require("memo.gpg")

			local prompts = 0
			gpg.prompt_passphrase = function()
				prompts = prompts + 1
				return password_arg
			end

			local original = vim.system
			local probes = 0
			vim.system = function(cmd, opts, on_exit)
				if
					type(cmd) == "table"
					and cmd[1] == "gpg"
					and vim.tbl_contains(cmd, "--sign")
					and not vim.tbl_contains(cmd, "--passphrase-fd")
				then
					probes = probes + 1
				end
				return original(cmd, opts, on_exit)
			end

			local first = gpg.unlock_key(encrypted_arg)
			local probes_after_first = probes
			local second = gpg.unlock_key(encrypted_arg)
			local probes_after_second = probes

			vim.system = original
			return {
				first = first,
				second = second,
				prompts = prompts,
				probes_after_first = probes_after_first,
				probes_after_second = probes_after_second,
			}
		end, password, encrypted)

		ok(result.first)
		ok(result.second)
		-- Caching the passphrase unlocks the key, so the second call neither
		-- prompts nor probes the agent.
		eq(1, result.prompts)
		eq(1, result.probes_after_first)
		eq(1, result.probes_after_second)
	end)

	it("forgets the cached unlock when a decrypt still fails", function()
		local encrypted = "/tmp/gpg_forget_on_fail.txt.gpg"

		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		-- A `memo` that fails, so the key is (cached as) unlocked yet the
		-- decrypt reaches its failure path.
		local fake_dir = vim.fn.tempname()
		vim.fn.mkdir(fake_dir, "p")
		helpers.write_file(fake_dir .. "/memo", "#!/bin/sh\nexit 1\n")
		vim.fn.system({ "chmod", "+x", fake_dir .. "/memo" })

		local result = n.exec_lua(function(...)
			local encrypted_arg, fake_dir_arg = ...
			local gpg = require("memo.gpg")

			local original = vim.system
			local probes = 0
			vim.system = function(cmd, opts, on_exit)
				if
					type(cmd) == "table"
					and cmd[1] == "gpg"
					and vim.tbl_contains(cmd, "--sign")
					and not vim.tbl_contains(cmd, "--passphrase-fd")
				then
					probes = probes + 1
				end
				return original(cmd, opts, on_exit)
			end

			-- Warm the cache: one probe, then a cache hit.
			gpg.unlock_key(encrypted_arg)
			gpg.unlock_key(encrypted_arg)
			local warmed = probes

			vim.env.PATH = fake_dir_arg .. ":" .. vim.env.PATH
			local done = false
			gpg.decrypt(encrypted_arg, nil, {}, function()
				done = true
			end)
			vim.wait(5000, function()
				return done
			end)

			-- The cached unlock was dropped, so this has to probe again.
			gpg.unlock_key(encrypted_arg)
			local after_fail = probes

			vim.system = original
			return { warmed = warmed, after_fail = after_fail }
		end, encrypted, fake_dir)

		eq(1, result.warmed)
		eq(2, result.after_fail)
	end)

	it("hands every caller its own copy of the key IDs", function()
		local encrypted = "/tmp/gpg_packets_copy.txt.gpg"

		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = n.exec_lua(function(...)
			local encrypted_arg = ...
			local gpg = require("memo.gpg")

			local first = gpg.get_file_key_ids(encrypted_arg)
			-- Callers may sort or empty what they get; the cache must not follow.
			table.remove(first, 1)

			local second = gpg.get_file_key_ids(encrypted_arg)
			return { first = first, second = second }
		end, encrypted)

		eq({}, result.first)
		eq(1, #result.second)
	end)

	it("reads the packets again when gpg cannot parse the file", function()
		local plain = "/tmp/gpg_packets_unreadable.txt"
		helpers.write_file(plain, "not an encrypted note")

		local gpg = require("memo.gpg")
		local original = vim.system
		local reads = 0
		vim.system = function()
			reads = reads + 1
			return {
				wait = function()
					return { code = 2, signal = 0, stdout = "", stderr = "no valid OpenPGP data found" }
				end,
			} --[[@as vim.SystemObj]]
		end

		-- The file exists, so it could be cached: only the failed read keeps it
		-- out, and the second call has to shell out again.
		local first = gpg.get_file_key_ids(plain)
		local second = gpg.get_file_key_ids(plain)

		vim.system = original

		eq(2, reads)
		eq({}, first)
		eq({}, second)
	end)

	it("keeps the packets and unlock cached across decrypts", function()
		local encrypted = "/tmp/gpg_decrypt_cache.txt.gpg"

		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = n.exec_lua(function(...)
			local encrypted_arg = ...
			local gpg = require("memo.gpg")

			local original = vim.system
			local reads, probes = 0, 0
			vim.system = function(cmd, opts, on_exit)
				if type(cmd) == "table" and cmd[1] == "gpg" then
					if vim.tbl_contains(cmd, "--list-packets") then
						reads = reads + 1
					end
					if vim.tbl_contains(cmd, "--sign") and not vim.tbl_contains(cmd, "--passphrase-fd") then
						probes = probes + 1
					end
				end
				return original(cmd, opts, on_exit)
			end

			local first = assert(gpg.decrypt(encrypted_arg)):wait()
			local after_first = { reads = reads, probes = probes }
			local second = assert(gpg.decrypt(encrypted_arg)):wait()
			local after_second = { reads = reads, probes = probes }

			vim.system = original
			return {
				first = assert(first).code,
				second = assert(second).code,
				after_first = after_first,
				after_second = after_second,
			}
		end, encrypted)

		eq(0, result.first)
		eq(0, result.second)
		eq(1, result.after_first.reads)
		eq(1, result.after_first.probes)
		-- The second decrypt reads and probes nothing at all.
		eq(1, result.after_second.reads)
		eq(1, result.after_second.probes)
	end)
end)

describe("with no gpg keys", function()
	setup(function()
		helpers.setup_test_env()

		-- A keyring of its own, deliberately empty: key encryption has
		-- nothing to encrypt to, and no fallback is attempted.
		vim.env.GNUPGHOME = helpers.test_home() .. "/.gnupg-empty"
		vim.fn.mkdir(vim.env.GNUPGHOME, "p")
		vim.fn.system({ "chmod", "700", vim.env.GNUPGHOME })
	end)

	teardown(function()
		helpers.cleanup_test_env()
	end)

	it("fails to encrypt to a key, writing nothing, when the keyring has no keys", function()
		local note = "/tmp/memo_no_key.txt.gpg"

		local result = require("memo.gpg").encrypt(note, { "Hello world!" })

		-- No fallback to a passphrase: the write fails and no file appears.
		ok(assert(result).code ~= 0)
		eq(0, vim.fn.filereadable(note))
	end)

	it("encrypts with a passphrase when no key is available", function()
		local note = "/tmp/memo_no_key_sym.txt.gpg"
		local gpg = require("memo.gpg")
		local original = gpg.prompt_passphrase
		gpg.prompt_passphrase = function()
			return "no-key-pass"
		end

		local result = gpg.encrypt(note, { "Hello world!" }, { mode = "passphrase" })
		gpg.prompt_passphrase = original

		eq(0, assert(result).code)
		eq(1, vim.fn.filereadable(note))
		ok(helpers.is_symmetric_file(note))

		local decrypted = helpers.decrypt_symmetric_file(note, "no-key-pass")
		eq(0, decrypted.code)
		eq("Hello world!", vim.trim(decrypted.stdout or ""))
	end)
end)
