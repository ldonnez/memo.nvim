local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, after_each, setup, teardown =
	t.describe, t.it, t.before_each, t.after_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok

describe("crypto", function()
	before_each(function()
		helpers.restart(n)

		-- Load tested plugin
		n.exec_lua([[ M = require('memo.crypto') ]])
	end)

	describe("failure reporting", function()
		it("reports clear decryption errors through the public API", function()
			local cases = {
				{ "gpg: decryption failed: Bad session key\n", "GPG: incorrect passphrase or corrupted file" },
				{ "gpg: signing failed: Bad passphrase\n", "GPG: incorrect passphrase" },
				{ "gpg: decryption failed: No secret key\n", "GPG: no secret key available" },
				{ "  some other gpg failure\n", "some other gpg failure" },
				{ "", "GPG: decryption failed" },
			}
			for _, case in ipairs(cases) do
				local result = n.exec_lua(function(...)
					local stderr = ...
					require("memo.gpg").decrypt = function()
						return {
							wait = function()
								return { code = 2, stderr = stderr }
							end,
						}
					end
					local result_arg, err = require("memo.crypto").decrypt_to_stdout("note.gpg")
					return { failed = result_arg == nil, err = err }
				end, case[1])
				eq({ failed = true, err = case[2] }, result)
			end
			ok(n.exec_lua("return require('memo.crypto').decrypt_failure_reason == nil") == true)
		end)

		it("returns startup errors from decrypt_to_stdout", function()
			local result = n.exec_lua(function(...)
				require("memo.gpg").decrypt = function()
					return nil, "GPG: incorrect passphrase"
				end
				local decrypted, err = require("memo.crypto").decrypt_to_stdout("note.gpg")
				return { failed = decrypted == nil, err = err }
			end)
			eq({ failed = true, err = "GPG: incorrect passphrase" }, result)
		end)

		it("reports timeout as a clear decryption error", function()
			local result = n.exec_lua(function(...)
				require("memo.gpg").decrypt = function()
					return {
						wait = function()
							return { code = 124 }
						end,
					}
				end
				local result_arg, err = require("memo.crypto").decrypt_to_stdout("note.gpg")
				return { failed = result_arg == nil, err = err }
			end)
			eq({ failed = true, err = "GPG: decryption timed out" }, result)
		end)

		it("reports encryption errors through the public API", function()
			local result = n.exec_lua(function(...)
				require("memo.gpg").encrypt = function()
					return { code = 1, stderr = "  some gpg failure\n" }
				end
				local encrypted, err = require("memo.crypto").encrypt_from_stdin("note.gpg", {})
				return {
					failed = not encrypted,
					err = err,
				}
			end)
			eq({
				failed = true,
				err = "some gpg failure",
			}, result)
		end)
	end)

	describe("with gpg key without password", function()
		setup(function()
			helpers.setup_test_env()
			helpers.create_gpg_key("mock@example.com")
		end)

		teardown(function()
			helpers.cleanup_test_env()
		end)

		it("correctly encrypts from stdin", function()
			local encrypted = vim.env.HOME .. "/stdin_test.md.gpg"
			local test_lines = { "Hello World", "Line 2" }

			local success = n.exec_lua(function(...)
				local test_lines_arg, encrypted_arg = ...
				return require("memo.crypto").encrypt_from_stdin(encrypted_arg, test_lines_arg)
			end, test_lines, encrypted)

			local exists = n.fn.filereadable(encrypted)
			local lines = n.fn.readfile(encrypted)
			ok(success)
			eq(1, exists)
			eq("-----BEGIN PGP MESSAGE-----", lines[1])
		end)

		it("decrypt_to_buffer: decrypts content and ensures cursor stays on top of file", function()
			local path = "/tmp/test.md.gpg"

			helpers.encrypt_file(path, "Line 1\nLine 2\nLine 3\n\n")

			n.exec_lua(function(...)
				local path_arg = ...
				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)

				require("memo.crypto").decrypt_to_buffer(path_arg, bufnr, function(_, _)
					vim.b.decrypting = false
				end)
			end, path)

			t.retry(nil, 5000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)
			local cursor = n.api.nvim_win_get_cursor(0)

			eq(4, #lines)
			eq({ "Line 1", "Line 2", "Line 3", "" }, lines)
			eq({ 1, 0 }, cursor)
		end)

		it("decrypt_to_buffer: clears the buffer when decrypting empty content", function()
			local path = "/tmp/empty.md.gpg"
			helpers.encrypt_file(path, "")

			n.exec_lua(function(...)
				local path_arg = ...
				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)
				vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "Decrypting..." })

				require("memo.crypto").decrypt_to_buffer(path_arg, bufnr, function(result, _)
					vim.b.decrypting = false
					vim.b.decrypt_succeeded = result ~= nil
				end)
			end, path)

			t.retry(nil, 5000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)

			ok(n.exec_lua("return vim.b.decrypt_succeeded") == true)
			eq({ "" }, lines)
		end)

		it("decrypt_to_buffer: handles file without trailing newline", function()
			local path = "/tmp/no_newline.md.gpg"
			helpers.encrypt_file(path, "Line 1\nLine 2\nLine 3")

			n.exec_lua(function(...)
				local path_arg = ...
				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)

				require("memo.crypto").decrypt_to_buffer(path_arg, bufnr, function(_, _)
					vim.b.decrypting = false
				end)
			end, path)

			t.retry(nil, 5000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)
			eq({ "Line 1", "Line 2", "Line 3" }, lines)
		end)

		it("decrypt_to_buffer: correctly assembles fragmented data chunks without adding extra new lines", function()
			local path = "/tmp/chunk_test.md.gpg"
			helpers.encrypt_file(path, "Line 1\nLine 2\nLine 3\n\n")

			n.exec_lua(function(...)
				local path_arg = ...
				local gpg = require("memo.gpg")

				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)

				-- We mock gpg call to return chunks
				gpg.decrypt = function(_, _, opts, on_exit)
					local stdout = assert(assert(opts).stdout)
					assert(type(stdout) == "function")
					stdout(nil, "Line 1\nLi")
					vim.wait(10)
					stdout(nil, "ne 2\nLine 3")
					vim.wait(10)
					stdout(nil, "\n\n")

					assert(on_exit)({ code = 0, signal = 0 })
					return true -- truthy so decrypt_to_buffer treats it as started
				end

				require("memo.crypto").decrypt_to_buffer(path_arg, bufnr, function(_, _)
					vim.b.decrypting = false
				end)
			end, path)

			t.retry(nil, 5000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)

			eq({ "Line 1", "Line 2", "Line 3", "" }, lines)
		end)

		it("decrypt_to_buffer: preserves blank lines split across output callbacks", function()
			n.exec_lua(function(...)
				local gpg = require("memo.gpg")
				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)

				gpg.decrypt = function(_, _, opts, on_exit)
					local stdout = assert(assert(opts).stdout)
					assert(type(stdout) == "function")
					stdout(nil, "Line 1\n")
					stdout(nil, "\n")
					stdout(nil, "Line 2")
					stdout(nil, "\n")
					assert(on_exit)({ code = 0, signal = 0 })
					return true
				end

				require("memo.crypto").decrypt_to_buffer("/tmp/chunk-boundaries.gpg", bufnr, function()
					vim.b.decrypting = false
				end)
			end)

			t.retry(nil, 5000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			eq({ "Line 1", "", "Line 2" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
		end)

		it("decrypt_to_buffer: streams large output without dropping content", function()
			local path = "/tmp/large_test.md.gpg"
			local content = {}
			for i = 1, 2000 do
				content[i] = string.rep("x", 200) .. i
			end
			helpers.encrypt_file(path, table.concat(content, "\n") .. "\n")

			n.exec_lua(function(...)
				local path_arg = ...
				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)

				require("memo.crypto").decrypt_to_buffer(path_arg, bufnr, function()
					vim.b.decrypting = false
				end)
			end, path)

			t.retry(nil, 5000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)

			eq(2000, #lines)
			eq(content[1], lines[1])
			eq(content[2000], lines[2000])
		end)

		it("decrypt_to_buffer: ignores queued output when the buffer is deleted", function()
			n.command("messages clear")

			n.exec_lua(function(...)
				local gpg = require("memo.gpg")

				local bufnr = vim.api.nvim_create_buf(true, false)
				local original_set_lines = vim.api.nvim_buf_set_lines
				local writes = 0

				vim.api.nvim_buf_set_lines = function(target, ...)
					if target == bufnr then
						writes = writes + 1
					end

					return original_set_lines(target, ...)
				end

				-- Queue a flush, then delete the buffer before scheduled work runs.
				gpg.decrypt = function(_, _, opts, on_exit)
					local stdout = assert(assert(opts).stdout)
					assert(type(stdout) == "function")
					vim.g.exit_cb_called = false
					vim.g.settled = false
					stdout(nil, "Secret plaintext\n")
					vim.api.nvim_buf_delete(bufnr, { force = true })
					assert(on_exit)({ code = 0, signal = 0 })
					vim.schedule(function()
						vim.g.buffer_writes = writes
						vim.api.nvim_buf_set_lines = original_set_lines
						vim.g.settled = true
					end)
					return true
				end

				require("memo.crypto").decrypt_to_buffer("/tmp/dummy.gpg", bufnr, function()
					vim.g.exit_cb_called = true
				end)
			end)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return vim.g.settled") == true)
			end)

			ok(not n.exec_lua("return vim.g.exit_cb_called"))
			eq(0, n.exec_lua("return vim.g.buffer_writes"))
			eq("", n.exec_capture("messages"))
		end)

		it("decrypt_to_buffer: reports cancellation through the completion callback", function()
			n.exec_lua(function(...)
				local gpg = require("memo.gpg")
				gpg.decrypt = function()
					return nil
				end

				local bufnr = vim.api.nvim_create_buf(true, false)
				local returned = require("memo.crypto").decrypt_to_buffer("/tmp/dummy.gpg", bufnr, function(result, err)
					vim.b.callback_called = true
					vim.b.result_nil = result == nil
					vim.b.err_nil = err == nil
				end)

				vim.b.returned_nil = returned == nil
			end)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return vim.b.callback_called") == true)
			end)

			ok(n.exec_lua("return vim.b.returned_nil") == true)
			ok(n.exec_lua("return vim.b.err_nil") == true)
			ok(n.exec_lua("return vim.b.result_nil") == true)
		end)

		it("decrypt_to_buffer: reports startup errors through the completion callback", function()
			n.exec_lua(function(...)
				local gpg = require("memo.gpg")
				gpg.decrypt = function()
					return nil, "GPG: incorrect passphrase"
				end

				local bufnr = vim.api.nvim_create_buf(true, false)
				local returned = require("memo.crypto").decrypt_to_buffer("/tmp/dummy.gpg", bufnr, function(result, err)
					vim.b.callback_called = true
					vim.b.result_nil = result == nil
					vim.b.reason = err
				end)

				vim.b.returned_nil = returned == nil
			end)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return vim.b.callback_called") == true)
			end)

			ok(n.exec_lua("return vim.b.returned_nil") == true)
			ok(n.exec_lua("return vim.b.result_nil") == true)
			eq("GPG: incorrect passphrase", n.exec_lua("return vim.b.reason"))
		end)

		it("decrypt_to_stdout: decrypts content", function()
			local path = "/tmp/test.md.gpg"

			helpers.encrypt_file(path, "Line 1\nLine 2\nLine 3")

			local result = n.exec_lua("return require('memo.crypto').decrypt_to_stdout(...)", path)

			eq({ "Line 1", "Line 2", "Line 3" }, vim.split(result.stdout, "\n"))
		end)
	end)

	describe("with gpg key with password", function()
		local gpg_key_password = "test"

		setup(function()
			helpers.setup_test_env()
			helpers.create_gpg_key("mock-password@example.com", gpg_key_password)
		end)

		teardown(function()
			helpers.cleanup_test_env()
		end)

		after_each(function()
			helpers.kill_gpg_agent()
		end)

		it("decrypt_to_buffer: decrypts content when gpg key has password", function()
			local path = "/tmp/test-password.md.gpg"

			helpers.encrypt_file(path, "Line 1\nLine 2\nLine 3")

			n.exec_lua(function(...)
				local password, path_arg = ...
				local gpg = require("memo.gpg")

				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)

				gpg.prompt_passphrase = function()
					return password
				end

				require("memo.crypto").decrypt_to_buffer(path_arg, bufnr, function(_, _)
					vim.b.decrypting = false
				end)
			end, gpg_key_password, path)

			t.retry(nil, 5000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)

			eq({ "Line 1", "Line 2", "Line 3" }, lines)
		end)

		it("decrypt_to_stdout: decrypts content when gpg key has password", function()
			local path = "/tmp/test.md.gpg"

			helpers.encrypt_file(path, "Line 1\nLine 2\nLine 3")

			local result = n.exec_lua(function(...)
				local password, path_arg = ...
				local gpg = require("memo.gpg")

				gpg.prompt_passphrase = function()
					return password
				end

				return require("memo.crypto").decrypt_to_stdout(path_arg)
			end, gpg_key_password, path)

			eq({ "Line 1", "Line 2", "Line 3" }, vim.split(result.stdout, "\n"))
		end)
	end)

	describe("with a symmetric passphrase", function()
		local passphrase = "sym-pass"

		setup(function()
			helpers.setup_test_env()
		end)

		teardown(function()
			helpers.cleanup_test_env()
		end)

		it("decrypts a symmetric file into a buffer and keeps the passphrase", function()
			local path = vim.env.NOTES_DIR .. "/sym.md.gpg"

			helpers.encrypt_symmetric_file(path, "Line 1\nLine 2\n", passphrase)

			n.exec_lua(function(...)
				local password, path_arg = ...
				local gpg = require("memo.gpg")

				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)

				gpg.prompt_passphrase = function()
					return password
				end

				require("memo.crypto").decrypt_to_buffer(path_arg, bufnr, function(_, _)
					vim.b.decrypting = false
				end)
			end, passphrase, path)

			t.retry(nil, 5000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)

			eq({ "Line 1", "Line 2" }, lines)
			-- The passphrase is kept in the buffer, so a later write reuses it.
			eq(passphrase, n.exec_lua("return vim.b.memo_symmetric_passphrase"))
		end)

		it("decrypts a symmetric file to stdout", function()
			local path = vim.env.NOTES_DIR .. "/sym.md.gpg"

			helpers.encrypt_symmetric_file(path, "Line 1\nLine 2", passphrase)

			local result = n.exec_lua(function(...)
				local password, path_arg = ...
				require("memo.gpg").prompt_passphrase = function()
					return password
				end

				return require("memo.crypto").decrypt_to_stdout(path_arg)
			end, passphrase, path)

			eq({ "Line 1", "Line 2" }, vim.split(result.stdout, "\n"))
		end)

		it("decrypt_to_stdout: hands the failure back without notifying", function()
			local path = vim.env.NOTES_DIR .. "/sym.md.gpg"

			helpers.encrypt_symmetric_file(path, "Line 1\n", passphrase)

			n.exec_lua(function(...)
				local path_arg = ...
				require("memo.gpg").prompt_passphrase = function()
					return "wrong"
				end

				local result, err = require("memo.crypto").decrypt_to_stdout(path_arg)
				vim.g.result_nil = result == nil
				vim.g.fail_reason = err
			end, path)

			ok(n.exec_lua("return vim.g.result_nil") == true)
			eq("GPG: incorrect passphrase or corrupted file", n.exec_lua("return vim.g.fail_reason"))
			-- gpg reports failures to the caller, not to the user.
			eq("", n.exec_capture("messages"))
		end)

		it("writes a symmetric note back symmetrically without prompting again", function()
			local path = vim.env.NOTES_DIR .. "/sym.md.gpg"

			helpers.encrypt_symmetric_file(path, "Line 1\n", passphrase)

			n.exec_lua(function(...)
				local password, path_arg = ...
				local gpg = require("memo.gpg")
				local prompts = 0

				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)

				gpg.prompt_passphrase = function()
					prompts = prompts + 1
					return password
				end

				require("memo.crypto").decrypt_to_buffer(path_arg, bufnr, function(_, _)
					vim.b.decrypting = false
					require("memo.crypto").encrypt_from_stdin(path_arg, { "Rewritten" }, bufnr)
					vim.b.prompts = prompts
					vim.b.done = true
				end)
			end, passphrase, path)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return vim.b.done") == true)
			end)

			eq(1, n.exec_lua("return vim.b.prompts"))

			ok(helpers.is_symmetric_file(path))

			local decrypted = helpers.decrypt_symmetric_file(path, passphrase)
			eq("Rewritten", vim.trim(decrypted.stdout or ""))
		end)

		it("fails when the passphrase is wrong", function()
			local path = vim.env.NOTES_DIR .. "/sym.md.gpg"

			helpers.encrypt_symmetric_file(path, "Line 1\n", passphrase)

			n.exec_lua(function(...)
				local path_arg = ...
				require("memo.gpg").prompt_passphrase = function()
					return "wrong"
				end

				local bufnr = vim.api.nvim_create_buf(true, false)
				vim.api.nvim_win_set_buf(0, bufnr)

				require("memo.crypto").decrypt_to_buffer(path_arg, bufnr, function(result, err)
					vim.b.failed = result == nil and err ~= nil
					vim.b.done = true
				end)
			end, path)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return vim.b.done") == true)
			end)

			ok(n.exec_lua("return vim.b.failed") == true)
		end)

		it("prompts once, returns nothing and stays silent when the prompt is dismissed", function()
			local path = vim.env.NOTES_DIR .. "/sym.md.gpg"

			helpers.encrypt_symmetric_file(path, "Line 1\n", passphrase)

			n.exec_lua(function(...)
				local path_arg = ...
				require("memo.gpg").prompt_passphrase = function()
					vim.g.sym_prompts = (vim.g.sym_prompts or 0) + 1
					return ""
				end

				vim.g.sym_prompts = 0
				vim.g.sym_stdout = "unset"

				local result = require("memo.crypto").decrypt_to_stdout(path_arg)
				vim.g.sym_stdout = result == nil and "nil" or "object"
			end, path)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return vim.g.sym_stdout") ~= "unset")
			end)

			eq("nil", n.exec_lua("return vim.g.sym_stdout"))
			eq(1, n.exec_lua("return vim.g.sym_prompts"))
			-- A dismissed prompt is a cancellation, not a failure to report.
			eq("", n.exec_capture("messages"))
		end)

		it("does not re-encrypt a symmetric note when the passphrase is dismissed", function()
			local path = vim.env.NOTES_DIR .. "/sym.md.gpg"

			helpers.encrypt_symmetric_file(path, "Line 1\n", passphrase)

			n.exec_lua(function(...)
				local path_arg = ...
				require("memo.gpg").prompt_passphrase = function()
					return ""
				end

				-- A dismissed prompt is a cancellation: it returns false without an error.
				local success, err = require("memo.crypto").encrypt_from_stdin(path_arg, { "Rewritten" })
				vim.g.dismissed = success == false and err == nil
			end, path)

			ok(n.exec_lua("return vim.g.dismissed") == true)
			ok(helpers.is_symmetric_file(path))
			eq("Line 1", vim.trim(helpers.decrypt_symmetric_file(path, passphrase).stdout or ""))
		end)
	end)
end)
