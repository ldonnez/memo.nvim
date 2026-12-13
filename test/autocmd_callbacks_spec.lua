local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, setup, teardown = t.describe, t.it, t.before_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok
local expect_events = t.expect_events

describe("autocmd", function()
	setup(function()
		helpers.setup_test_env()
		helpers.create_gpg_key("mock@example.com")
	end)

	teardown(function()
		helpers.cleanup_test_env()
	end)

	before_each(function()
		helpers.restart(n)

		n.exec_lua(function(dir)
			require("test.helpers").register_autocmds(dir)
		end, vim.env.NOTES_DIR)
	end)

	it("disables swap and unsafe files for GPG notes", function()
		local plain = vim.env.NOTES_DIR .. "/secret.md"
		local encrypted = plain .. ".gpg"

		helpers.encrypt_file(encrypted, "Hello World!")

		n.command("edit " .. encrypted)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		local swap = n.exec_lua("return vim.bo.swapfile")
		local undo = n.exec_lua("return vim.bo.undofile")
		local encoding = n.exec_lua("return vim.bo.fileencoding")

		ok(not swap)
		ok(not undo)
		eq("utf-8", encoding)
	end)

	it("disables persistent storage before asynchronous decryption starts", function()
		local encrypted = vim.env.NOTES_DIR .. "/early-options.md.gpg"
		helpers.encrypt_file(encrypted, "Secret plaintext")

		-- Keep the callback from completing decryption, so options can only be
		-- disabled before plaintext would be streamed into the buffer.
		n.exec_lua(function(...)
			require("memo.crypto").decrypt_to_buffer = function() end
		end)

		n.command("edit " .. vim.fn.fnameescape(encrypted))

		ok(not n.exec_lua("return vim.bo.swapfile"))
		ok(not n.exec_lua("return vim.bo.undofile"))
	end)

	it("cancels decryption when the note buffer is wiped", function()
		local encrypted = vim.env.NOTES_DIR .. "/cancel-on-wipe.md.gpg"
		helpers.encrypt_file(encrypted, "Secret plaintext")

		n.exec_lua(function(...)
			local task = {}
			function task.close()
				vim.g.decrypt_task_closed = true
			end

			require("memo.crypto").decrypt_to_buffer = function()
				return task
			end
		end)

		n.command("edit " .. vim.fn.fnameescape(encrypted))
		n.command("bdelete!")

		ok(n.exec_lua("return vim.g.decrypt_task_closed") == true)
	end)

	it("triggers decryption when opening a .gpg file", function()
		local plain = vim.env.NOTES_DIR .. "/secret.md"
		local encrypted = plain .. ".gpg"

		helpers.encrypt_file(encrypted, "Hello world!")

		helpers.track_autocmds(n, { "BufReadPre", "BufReadPost" }, encrypted)

		n.command("edit " .. encrypted)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)
		local buffer_name = n.api.nvim_buf_get_name(0)

		local buf = n.api.nvim_get_current_buf()
		local filetype = n.api.nvim_get_option_value("filetype", { buf = buf })
		eq("markdown", filetype)

		eq({ "Hello world!" }, lines)
		eq("secret.md.gpg", vim.fn.fnamemodify(buffer_name, ":t"))
		expect_events({ "BufReadPre", "BufReadPost" }, helpers.autocmd_events(n), "read autocmds")
	end)

	it("matches a notes dir containing glob metacharacters", function()
		local notes = vim.env.NOTES_DIR .. "/notes[1]"
		vim.fn.mkdir(notes, "p")

		local encrypted = notes .. "/secret.md.gpg"
		helpers.encrypt_file(encrypted, "Hello world!")

		-- Set before the plugin loads: its pattern is built once from the notes
		-- dir, and a raw "[" would otherwise be read as a character class.
		helpers.restart(n, { "--cmd", "let g:memo_notes_dir = '" .. notes .. "'" })

		n.command("edit " .. vim.fn.fnameescape(encrypted))

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		eq({ "Hello world!" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
	end)

	it("ensures not writing when decrypting", function()
		local plain = vim.env.NOTES_DIR .. "/secret.md"
		local encrypted = plain .. ".gpg"

		helpers.encrypt_file(encrypted, "Hello world!")

		n.exec_lua(function(...)
			local crypto = require("memo.crypto")

			crypto.decrypt_to_buffer = function(_, bufnr, on_exit)
				return vim.defer_fn(function()
					vim.bo[bufnr].modifiable = true
					vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "Hello world!" })
					vim.bo[bufnr].modified = false
					vim.bo[bufnr].modifiable = false

					on_exit({ code = 0, signal = 0 })
				end, 1000)
			end
		end)

		n.command("edit " .. encrypted)

		ok(n.exec_lua("return vim.b.decrypting") == true)
		ok(n.exec_lua("return vim.b.hash") == vim.NIL)

		n.command("write")

		ok(n.exec_lua("return vim.b.decrypting") == true)
		ok(n.exec_lua("return vim.b.hash") == vim.NIL)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		ok(not n.exec_lua("return vim.b.decrypting"))
		ok(n.exec_lua("return vim.b.hash") ~= vim.NIL)

		local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)

		eq({ "Hello world!" }, lines)
	end)

	it("does not trigger decryption when existing .md file is opened; reencrypts it after saving", function()
		local plain = vim.env.NOTES_DIR .. "/existing.md"
		helpers.write_file(plain, "Hello world")

		n.command("edit " .. plain)

		local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)
		local buffer_name = n.api.nvim_buf_get_name(0)

		eq({ "Hello world" }, lines)
		eq(plain, buffer_name)

		n.command("write")

		local new_buffer_name_after_write = n.api.nvim_buf_get_name(0)

		local decrypted_result = helpers.decrypt_file(plain .. ".asc")

		eq("Hello world\n", decrypted_result.stdout)
		eq(plain .. ".asc", new_buffer_name_after_write)
	end)

	it("does not overwrite a note that is already open in another buffer", function()
		local plain = vim.env.NOTES_DIR .. "/already-open.md"
		local encrypted = plain .. ".asc"

		helpers.write_file(plain, "Plaintext original")
		helpers.encrypt_file(encrypted, "Encrypted original")

		n.command("edit " .. vim.fn.fnameescape(encrypted))
		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		n.command("edit " .. vim.fn.fnameescape(plain))
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "Updated plaintext" })
		n.command("write")

		t.retry(nil, 5000, function()
			ok(n.exec_capture("messages"):find("already open in another buffer", 1, true) ~= nil)
		end)

		eq(plain, n.api.nvim_buf_get_name(0))
		eq({ "Plaintext original" }, vim.fn.readfile(plain))
		eq("Encrypted original", helpers.decrypt_file(encrypted).stdout)
	end)

	it("does not overwrite an existing encrypted destination", function()
		local plain = vim.env.NOTES_DIR .. "/destination-exists.md"
		local encrypted = plain .. ".asc"

		helpers.write_file(plain, "Plaintext original")
		helpers.encrypt_file(encrypted, "Encrypted original")

		n.command("edit " .. vim.fn.fnameescape(plain))
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "Updated plaintext" })
		n.command("write")

		t.retry(nil, 5000, function()
			ok(n.exec_capture("messages"):find("encrypted destination already exists", 1, true) ~= nil)
		end)

		eq(plain, n.api.nvim_buf_get_name(0))
		eq({ "Plaintext original" }, vim.fn.readfile(plain))
		eq("Encrypted original", helpers.decrypt_file(encrypted).stdout)
	end)

	it("automatically encrypts a new .md file saved in notes dir", function()
		local plain = vim.env.NOTES_DIR .. "/new_note.md"
		local encrypted = plain .. ".asc"

		vim.system({ "touch", plain }):wait()

		helpers.track_autocmds(n, { "BufNewFile", "BufReadPre", "BufReadPost" }, plain)

		n.command("edit " .. plain)
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "My new private note" })
		n.command("write")

		local new_buffer_name = n.api.nvim_buf_get_name(0)
		local plaintext_file_exists = vim.fn.filereadable(plain) == 1
		local encrypted_file_exists = vim.fn.filereadable(encrypted) == 1

		eq(encrypted, new_buffer_name)
		ok(not plaintext_file_exists)
		ok(encrypted_file_exists)
		expect_events({ "BufNewFile" }, helpers.autocmd_events(n), "new-file autocmds")
	end)

	it("encrypts the content BufWritePre transformed, not the earlier snapshot", function()
		local plain = vim.env.NOTES_DIR .. "/formatted.md"
		local encrypted = plain .. ".asc"

		vim.system({ "touch", plain }):wait()

		-- A formatter-style BufWritePre rewrites the buffer on save.
		n.exec_lua(function(...)
			local path = ...
			vim.api.nvim_create_autocmd("BufWritePre", {
				pattern = path,
				callback = function()
					vim.api.nvim_buf_set_lines(0, 0, -1, false, { "rewritten by BufWritePre" })
				end,
			})
		end, plain)

		n.command("edit " .. plain)
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "original content" })
		n.command("write")

		local buffer_lines = n.api.nvim_buf_get_lines(0, 0, -1, false)
		eq({ "rewritten by BufWritePre" }, buffer_lines)

		-- The encrypted file has to match the formatted buffer, not the text
		-- that was there before BufWritePre ran.
		local decrypted = helpers.decrypt_file(encrypted)
		eq("rewritten by BufWritePre\n", decrypted.stdout)

		-- The hash is derived from the same post-BufWritePre buffer, so an
		-- unchanged follow-up write is a no-op.
		n.command("messages clear")
		n.command("write")
		eq("No changes detected", n.exec_capture("messages"))
	end)

	it("automatically encrypts a new file without extension saved in notes dir", function()
		local plain = vim.env.NOTES_DIR .. "/new_note"
		local encrypted = plain .. ".asc"

		vim.system({ "touch", plain }):wait()

		n.command("edit " .. plain)
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "My new private note" })
		n.command("write")

		local new_buffer_name = n.api.nvim_buf_get_name(0)
		local plaintext_file_exists = vim.fn.filereadable(plain) == 1
		local encrypted_file_exists = vim.fn.filereadable(encrypted) == 1

		eq(encrypted, new_buffer_name)
		ok(not plaintext_file_exists)
		ok(encrypted_file_exists)
	end)

	it("automatically encrypts a new .md.gpg file saved in notes dir", function()
		local plain = vim.env.NOTES_DIR .. "/new_note.md"
		local encrypted = plain .. ".gpg"

		vim.system({ "touch", encrypted }):wait()

		n.command("edit " .. encrypted)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		n.api.nvim_buf_set_lines(0, 0, -1, false, { "My new private note" })
		n.command("write")

		local new_buffer_name = n.api.nvim_buf_get_name(0)
		local plaintext_file_exists = vim.fn.filereadable(plain) == 1
		local encrypted_file_exists = vim.fn.filereadable(encrypted) == 1

		eq(encrypted, new_buffer_name)
		ok(not plaintext_file_exists)
		ok(encrypted_file_exists)
	end)

	it("keeps the plaintext and reports a deferred error when deleting it fails", function()
		local plain = vim.env.NOTES_DIR .. "/deletefail.md"
		local encrypted = plain .. ".asc"
		helpers.write_file(plain, "content")

		n.exec_lua(function(...)
			vim.fn.delete = function()
				return -1
			end
		end)

		n.command("edit " .. plain)
		n.command("write")

		t.retry(nil, 5000, function()
			ok(n.exec_capture("messages"):find("Failed to delete plaintext note", 1, true) ~= nil)
		end)

		eq(plain, n.api.nvim_buf_get_name(0))
		eq(1, vim.fn.filereadable(plain))
		eq(1, vim.fn.filereadable(encrypted))
	end)

	it("keeps the plaintext and reports a deferred error when encryption fails on write", function()
		local plain = vim.env.NOTES_DIR .. "/encfail.md"
		helpers.write_file(plain, "content")

		-- Force a failing `memo encrypt` invocation.
		n.exec_lua(function(...)
			local crypto = require("memo.crypto")
			crypto.encrypt_from_stdin = function()
				return nil, "boom"
			end
		end)

		n.command("edit " .. plain)
		n.command("write")

		t.retry(nil, 5000, function()
			ok(n.exec_capture("messages") == "boom")
		end)

		-- Nothing was saved: the buffer keeps its plaintext name and the
		-- unencrypted file is left untouched.
		eq(plain, n.api.nvim_buf_get_name(0))
		eq(1, vim.fn.filereadable(plain))
		eq(0, vim.fn.filereadable(plain .. ".gpg"))
	end)

	it("does not re-encrypt (no-op) if content hasn't changed", function()
		local encrypted = vim.env.NOTES_DIR .. "/unchanged.md.gpg"

		helpers.encrypt_file(encrypted, "Hello world!")

		helpers.track_autocmds(n, { "BufWritePre", "BufWritePost" }, encrypted)

		n.command("edit " .. encrypted)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		n.command("write")

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		local messages = n.exec_capture("messages")
		eq("No changes detected", messages)

		n.command("messages clear")
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "My new private note" })
		n.command("write")

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		local messages2 = n.exec_capture("messages")
		eq("", messages2)

		n.command("write")

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		local messages3 = n.exec_capture("messages")
		eq("No changes detected", messages3)
		-- This test writes several times; assert the set of events instead of
		-- their exact (asynchronous) order.
		local seen = {}
		for _, event in ipairs(helpers.autocmd_events(n)) do
			seen[event] = true
		end
		local write_events = vim.tbl_keys(seen)
		table.sort(write_events)
		expect_events({ "BufWritePost", "BufWritePre" }, write_events, "write autocmds")
	end)

	it("wipes buffer if decryption fails", function()
		local test_file = vim.env.NOTES_DIR .. "/broken.md.gpg"
		vim.fn.writefile({ "-----BEGIN PGP MESSAGE-----", "not really encrypted" }, test_file)

		local target_bufnr = n.exec_lua(function(...)
			local path = ...
			pcall(function()
				vim.cmd("edit " .. vim.fn.fnameescape(path))
			end)

			return vim.api.nvim_get_current_buf()
		end, test_file)

		t.retry(nil, 5000, function()
			ok(not n.api.nvim_buf_is_valid(target_bufnr))
		end)
		local is_valid = n.api.nvim_buf_is_valid(target_bufnr)
		ok(not is_valid)
	end)

	it("does not trigger logic for files outside notes_dir", function()
		local outside_dir = vim.env.HOME .. "/outside"
		vim.fn.mkdir(outside_dir, "p")
		local outside_file = outside_dir .. "/normal.md"

		-- The native harness disables 'swapfile' globally; enable it to check
		-- that the plugin does not disable it for files outside the notes dir.
		n.command("set swapfile")
		n.command("edit " .. outside_file)
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "Normal stuff" })
		n.command("write")

		local result = n.exec_lua("return " .. [[
            {
                swap = vim.opt_local.swapfile:get(),
                is_gpg = vim.api.nvim_buf_get_name(0):match("%.gpg$") ~= nil
            }
        ]])

		ok(result.swap)
		ok(not result.is_gpg)
	end)

	it("leaves a directory in the notes dir to the directory handler", function()
		local dir = vim.env.NOTES_DIR .. "/journals"
		vim.fn.mkdir(dir, "p")

		-- `:edit` on a directory is a listing request, and resolving it as a note
		-- notifies at ERROR level, which raises inside the autocmd.
		local success = pcall(n.command, "edit " .. dir)

		ok(success)
		eq(nil, n.exec_capture("messages"):find("resolve_note_file", 1, true))
	end)

	it("triggers decryption when opening a scratch .gpg file", function()
		local scratch_dir = vim.fs.joinpath(vim.fn.stdpath("data") --[[@as string]], "memo-scratch")
		local encrypted = vim.fs.joinpath(scratch_dir, "test.gpg")

		vim.fn.mkdir(scratch_dir, "p")
		helpers.encrypt_file(encrypted, "Scratch secret!")

		n.command("edit " .. encrypted)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)
		local buffer_name = n.api.nvim_buf_get_name(0)

		eq({ "Scratch secret!" }, lines)
		eq(encrypted, buffer_name)
	end)

	it("encrypts changes when writing a scratch .gpg file", function()
		local scratch_dir = vim.fs.joinpath(vim.fn.stdpath("data") --[[@as string]], "memo-scratch")
		local encrypted = vim.fs.joinpath(scratch_dir, "test.gpg")

		vim.fn.mkdir(scratch_dir, "p")
		helpers.encrypt_file(encrypted, "Original")

		n.command("edit " .. encrypted)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		n.api.nvim_buf_set_lines(0, 0, -1, false, { "Updated scratch" })
		n.command("write")

		local decrypted = helpers.decrypt_file(encrypted)

		eq("Updated scratch\n", decrypted.stdout)
		eq(encrypted, n.api.nvim_buf_get_name(0))
	end)

	it("keeps a scratch .gpg file when its buffer is deleted", function()
		local scratch_dir = vim.fs.joinpath(vim.fn.stdpath("data") --[[@as string]], "memo-scratch")
		local encrypted = vim.fs.joinpath(scratch_dir, "_home_user_project-scratch.gpg")

		vim.fn.mkdir(scratch_dir, "p")
		helpers.encrypt_file(encrypted, "Temporary scratch")

		n.command("edit " .. encrypted)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		eq(1, vim.fn.filereadable(encrypted))

		n.command("bdelete!")

		eq(1, vim.fn.filereadable(encrypted))
	end)

	it("does not delete gpg files in a similarly named directory", function()
		local scratch_dir = vim.fs.joinpath(vim.fn.stdpath("data") --[[@as string]], "memo-scratch")
		local outside_dir = scratch_dir .. "-backup"
		local encrypted = vim.fs.joinpath(outside_dir, "_home_user_project-scratch.gpg")

		vim.fn.mkdir(outside_dir, "p")
		helpers.encrypt_file(encrypted, "Do not delete")

		n.command("edit " .. encrypted)
		n.command("bdelete!")

		eq(1, vim.fn.filereadable(encrypted))
	end)

	it("does not delete a regular gpg file outside notes and scratch directories", function()
		local outside_dir = vim.fs.joinpath(assert(vim.env.HOME), "outside")
		local encrypted = vim.fs.joinpath(outside_dir, "important.gpg")

		vim.fn.mkdir(outside_dir, "p")
		helpers.encrypt_file(encrypted, "Do not delete")

		n.command("edit " .. encrypted)

		eq(1, vim.fn.filereadable(encrypted))

		n.command("bdelete!")

		eq(1, vim.fn.filereadable(encrypted))
	end)

	it("does not decrypt .gitignore files in the notes dir", function()
		local plain = vim.env.NOTES_DIR .. "/.gitignore"
		helpers.write_file(plain, "*.gpg\n")

		n.command("edit " .. plain)

		eq(plain, n.api.nvim_buf_get_name(0))
		eq(vim.NIL, n.exec_lua("return vim.b.decrypting"))
		eq(0, vim.fn.filereadable(plain .. ".gpg"))
		eq({ "*.gpg" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
	end)

	it("does not decrypt files under a .git directory", function()
		local config = vim.env.NOTES_DIR .. "/.git/config"
		vim.fn.mkdir(vim.fn.fnamemodify(config, ":h"), "p")
		helpers.write_file(config, "[core]\n")

		n.command("edit " .. config)

		eq(config, n.api.nvim_buf_get_name(0))
		eq(vim.NIL, n.exec_lua("return vim.b.decrypting"))
		eq(0, vim.fn.filereadable(config .. ".gpg"))
		eq({ "[core]" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
	end)

	it("honors custom ignore patterns set via vim.g.memo_ignore_patterns", function()
		n.exec_lua(function(...)
			vim.g.memo_ignore_patterns = { "**/pending/**" }

			-- Rerun setup to ensure the custom global is picked up.
			require("memo.config").setup()
		end)

		local plain = vim.env.NOTES_DIR .. "/pending/draft.md"
		vim.fn.mkdir(vim.fn.fnamemodify(plain, ":h"), "p")
		helpers.write_file(plain, "draft")

		n.command("edit " .. plain)

		eq(plain, n.api.nvim_buf_get_name(0))
		eq(vim.NIL, n.exec_lua("return vim.b.decrypting"))
		eq(0, vim.fn.filereadable(plain .. ".gpg"))
		eq({ "draft" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
	end)

	it("does not write encrypted .gpg for ignored files", function()
		local plain = vim.env.NOTES_DIR .. "/.gitignore"
		helpers.write_file(plain, "*.gpg\n")

		n.command("edit " .. plain)
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "*.md" })
		n.command("write")

		eq(plain, n.api.nvim_buf_get_name(0))
		eq(0, vim.fn.filereadable(plain .. ".gpg"))
		eq({ "*.md" }, vim.fn.readfile(plain))
	end)

	it("keeps _scratch-priority_ files ignored even when args.file is a bare relative basename", function()
		local plain = vim.env.NOTES_DIR .. "/.gitignore"
		helpers.write_file(plain, "*.gpg\n")

		-- Reproduce `args.file == ".gitignore"` (no directory prefix), which is
		-- how the name arrives when editing the file from inside the notes dir.
		n.command("cd " .. vim.env.NOTES_DIR)
		n.command("edit .gitignore")

		eq(plain, n.api.nvim_buf_get_name(0))
		eq({ "*.gpg" }, n.api.nvim_buf_get_lines(0, 0, -1, false))

		n.api.nvim_buf_set_lines(0, 0, -1, false, { "*.md" })
		n.command("write")

		eq(plain, n.api.nvim_buf_get_name(0))
		eq(0, vim.fn.filereadable(plain .. ".gpg"))
		eq({ "*.md" }, vim.fn.readfile(plain))
	end)

	it("wipes the buffer when the passphrase cannot be obtained (auth aborted)", function()
		local encrypted = vim.env.NOTES_DIR .. "/locked.md.gpg"
		helpers.encrypt_file(encrypted, "secret")

		n.exec_lua(function(...)
			local gpg = require("memo.gpg")
			gpg.unlock_key = function()
				return false
			end
		end)

		local target_bufnr = n.exec_lua(function(...)
			local path = ...
			pcall(function()
				vim.cmd("edit " .. vim.fn.fnameescape(path))
			end)

			return vim.api.nvim_get_current_buf()
		end, encrypted)

		t.retry(nil, 5000, function()
			ok(not n.api.nvim_buf_is_valid(target_bufnr))
		end)

		ok(not n.api.nvim_buf_is_valid(target_bufnr))
	end)

	it("keeps the .gpg extension of a note written by an older version of memo", function()
		local encrypted = vim.env.NOTES_DIR .. "/legacy.md.gpg"

		helpers.encrypt_file(encrypted, "legacy secret")

		n.command("edit " .. encrypted)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		eq({ "legacy secret" }, n.api.nvim_buf_get_lines(0, 0, -1, false))

		n.api.nvim_buf_set_lines(0, 0, -1, false, { "edited legacy secret" })
		n.command("write")

		-- Written back where it was, without a second .asc note next to it.
		eq(encrypted, n.api.nvim_buf_get_name(0))
		eq(0, vim.fn.filereadable(vim.env.NOTES_DIR .. "/legacy.md.asc"))
		eq("edited legacy secret\n", helpers.decrypt_file(encrypted).stdout)
	end)

	it("restores encrypted note buffers from a session", function()
		local encrypted = vim.env.NOTES_DIR .. "/session.md.gpg"
		local session = vim.fn.tempname() .. ".vim"

		helpers.encrypt_file(encrypted, "Restored secret")

		n.command("edit " .. encrypted)

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		eq("", n.exec_lua("return vim.bo.buftype"))

		n.command("mksession! " .. vim.fn.fnameescape(session))

		-- Restore the session in a fresh Neovim instance.
		helpers.restart(n)

		n.exec_lua(function(dir)
			require("test.helpers").register_autocmds(dir)
		end, vim.env.NOTES_DIR)

		n.command("source " .. vim.fn.fnameescape(session))

		t.retry(nil, 5000, function()
			ok(not n.exec_lua("return vim.b.decrypting"))
		end)

		local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)
		local buffer_name = n.api.nvim_buf_get_name(0)

		eq({ "Restored secret" }, lines)
		eq(encrypted, buffer_name)
		eq("", n.exec_lua("return vim.bo.buftype"))

		vim.fn.delete(session)
	end)

	it("reads ignored files in notes dirs whose path contains spaces", function()
		local dir = vim.env.NOTES_DIR .. "/space dir"
		vim.fn.mkdir(dir, "p")
		local plain = dir .. "/.gitignore"
		helpers.write_file(plain, "*.gpg\n")

		n.command("edit " .. vim.fn.fnameescape(plain))
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "*.md" })
		n.command("write")

		eq(plain, n.api.nvim_buf_get_name(0))
		eq(0, vim.fn.filereadable(plain .. ".gpg"))
		eq({ "*.md" }, vim.fn.readfile(plain))
	end)

	it("reads non-armored .gpg files in notes dirs whose path contains spaces", function()
		local dir = vim.env.NOTES_DIR .. "/space dir"
		vim.fn.mkdir(dir, "p")
		local plain = dir .. "/notes.gpg"
		helpers.write_file(plain, "plaintext not armored\n")

		n.command("edit " .. vim.fn.fnameescape(plain))

		eq(plain, n.api.nvim_buf_get_name(0))
		eq({ "plaintext not armored" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
	end)

	it("renames the buffer to an absolute note path when saving a relative edit", function()
		local plain = vim.env.NOTES_DIR .. "/relative.md"
		vim.system({ "touch", plain }):wait()

		n.command("cd " .. vim.env.NOTES_DIR)
		n.command("edit relative.md")
		n.api.nvim_buf_set_lines(0, 0, -1, false, { "My note" })
		n.command("write")

		eq(1, vim.fn.filereadable(plain .. ".asc"))
		eq(0, vim.fn.filereadable(plain))
		eq(plain .. ".asc", n.api.nvim_buf_get_name(0))
	end)

	describe("default ignored files", function()
		local ignored_files = {
			{ ".gitignore", "*.gpg\n" },
			{ ".gitattributes", "*.md text\n" },
			{ ".gitmodules", "[submodule]\n" },
			{ ".git/config", "[core]\n" },
			{ ".githooks/test.sh", "echo 'test'" },
			{ ".ignore", "*.test\n" },
		}

		for _, file in ipairs(ignored_files) do
			it("does not decrypt " .. file[1], function()
				local path = vim.env.NOTES_DIR .. "/" .. file[1]

				vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
				helpers.write_file(path, file[2])

				helpers.track_autocmds(n, { "BufReadPre", "BufReadPost" }, path)
				n.command("edit " .. path)

				eq(path, n.api.nvim_buf_get_name(0))
				eq(vim.NIL, n.exec_lua("return vim.b.decrypting"))
				eq(0, vim.fn.filereadable(path .. ".gpg"))
				eq(vim.split(file[2], "\n", { trimempty = true }), n.api.nvim_buf_get_lines(0, 0, -1, false))
				expect_events({ "BufReadPre", "BufReadPost" }, helpers.autocmd_events(n), "read autocmds")
			end)

			it("does not encrypt " .. file[1], function()
				local path = vim.env.NOTES_DIR .. "/" .. file[1]

				vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
				helpers.write_file(path, file[2])

				helpers.track_autocmds(n, { "BufWritePre", "BufWritePost" }, path)

				n.command("edit " .. path)
				n.api.nvim_buf_set_lines(0, 0, -1, false, { "updated content" })
				n.command("write")

				eq(path, n.api.nvim_buf_get_name(0))
				eq(0, vim.fn.filereadable(path .. ".gpg"))
				eq({ "updated content" }, vim.fn.readfile(path))
				expect_events({ "BufWritePre", "BufWritePost" }, helpers.autocmd_events(n), "write autocmds")
			end)
		end
	end)

	describe("AutoCmd patterns", function()
		before_each(function()
			helpers.restart(n)
		end)

		it("registers only one pattern when scratch dir equals notes dir", function()
			n.exec_lua(function(...)
				vim.g.memo_scratch_dir = vim.env.NOTES_DIR

				-- Rerun setup so the custom scratch directory is picked up.
				require("memo.config").setup()
				require("plugin.memo")
			end)

			local read_autocmds = n.api.nvim_get_autocmds({
				group = "MemoGpg",
				event = "BufReadCmd",
			})
			local write_autocmds = n.api.nvim_get_autocmds({
				group = "MemoGpg",
				event = "BufWriteCmd",
			})

			eq(1, #read_autocmds)
			eq(1, #write_autocmds)
			eq(vim.env.NOTES_DIR .. "/**", assert(read_autocmds[1]).pattern)
			eq(vim.env.NOTES_DIR .. "/**", assert(write_autocmds[1]).pattern)
		end)

		it("registers only one pattern when scratch dir is inside notes dir", function()
			n.exec_lua(function(...)
				vim.g.memo_scratch_dir = vim.env.NOTES_DIR .. "/scratch"

				-- Rerun setup so the custom scratch directory is picked up.
				require("memo.config").setup()
				require("plugin.memo")
			end)

			local read_autocmds = n.api.nvim_get_autocmds({
				group = "MemoGpg",
				event = "BufReadCmd",
			})
			local write_autocmds = n.api.nvim_get_autocmds({
				group = "MemoGpg",
				event = "BufWriteCmd",
			})

			eq(1, #read_autocmds)
			eq(1, #write_autocmds)
			eq(vim.env.NOTES_DIR .. "/**", assert(read_autocmds[1]).pattern)
			eq(vim.env.NOTES_DIR .. "/**", assert(write_autocmds[1]).pattern)
		end)

		it("registers separate patterns when scratch dir is outside notes dir", function()
			n.exec_lua(function(...)
				vim.g.memo_scratch_dir = vim.env.HOME .. "/memo-scratch"

				-- Rerun setup so the custom scratch directory is picked up.
				require("memo.config").setup()
				require("plugin.memo")
			end)

			local read_autocmds = n.api.nvim_get_autocmds({
				group = "MemoGpg",
				event = "BufReadCmd",
			})
			local write_autocmds = n.api.nvim_get_autocmds({
				group = "MemoGpg",
				event = "BufWriteCmd",
			})

			eq(2, #read_autocmds)
			eq(2, #write_autocmds)
			eq(vim.env.NOTES_DIR .. "/**", assert(read_autocmds[1]).pattern)
			eq(vim.env.NOTES_DIR .. "/**", assert(write_autocmds[1]).pattern)
			eq(vim.env.HOME .. "/memo-scratch" .. "/*", assert(read_autocmds[2]).pattern)
			eq(vim.env.HOME .. "/memo-scratch" .. "/*", assert(write_autocmds[2]).pattern)
		end)

		it("does not register a BufDelete autocmd", function()
			n.exec_lua(function(...)
				vim.g.memo_scratch_dir = vim.env.HOME .. "/memo-scratch"

				-- Rerun setup so the custom scratch directory is picked up.
				require("memo.config").setup()
				require("plugin.memo")
			end)

			local delete_autocmds = n.api.nvim_get_autocmds({
				group = "MemoGpg",
				event = "BufDelete",
			})

			eq(0, #delete_autocmds)
		end)
	end)
end)
