local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, after_each, setup, teardown =
	t.describe, t.it, t.before_each, t.after_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok

describe("save_as_note", function()
	before_each(function()
		helpers.restart(n)
	end)

	describe("with gpg key without password", function()
		setup(function()
			helpers.setup_test_env()
			helpers.create_gpg_key("mock@example.com")
		end)

		teardown(function()
			helpers.cleanup_test_env()
		end)

		it("saves a plain buffer in the notes dir and keeps it open", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Plain buffer content", "<Esc>")

			n.exec_lua("vim.fn.input = function() return 'plain' end")
			n.command("MemoSaveAsNote")

			local note = vim.env.NOTES_DIR .. "/plain.asc"
			eq(1, n.fn.filereadable(note))
			eq(source, n.api.nvim_buf_get_name(0))

			local result = helpers.decrypt_file(note)
			eq(0, result.code)
			ok(assert(result.stdout):find("Plain buffer content") ~= nil)
		end)

		it("saves a buffer not under the notes dir", function()
			local source = vim.env.HOME .. "/todo.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Unrelated content", "<Esc>")

			n.exec_lua("vim.fn.input = function() return 'imported' end")
			n.command("MemoSaveAsNote")

			local note = vim.env.NOTES_DIR .. "/imported.asc"
			eq(1, n.fn.filereadable(note))
			eq(source, n.api.nvim_buf_get_name(0))
		end)

		it("defaults to the notes dir path with the note extension", function()
			local note = vim.env.NOTES_DIR .. "/my-note.md.gpg"
			n.command("edit " .. vim.fn.fnameescape(note))
			n.feed("i", "content", "<Esc>")

			n.exec_lua(function(...)
				vim.g.input_default = nil
				vim.fn.input = function(_prompt, default)
					vim.g.input_default = default
					return default
				end
			end)
			n.command("MemoSaveAsNote")

			local saved = vim.env.NOTES_DIR .. "/my-note.md.asc"
			eq(vim.env.NOTES_DIR .. "/my-note.md.asc", n.exec_lua("return vim.g.input_default"))
			eq(1, n.fn.filereadable(saved))

			local result = helpers.decrypt_file(saved)
			eq(0, result.code)
			ok(assert(result.stdout):find("content") ~= nil)
		end)

		it("defaults to the notes dir path for buffers outside the notes dir", function()
			local path = vim.env.HOME .. "/todo.txt"
			n.command("edit " .. vim.fn.fnameescape(path))

			n.exec_lua(function(...)
				vim.g.input_default = nil
				vim.fn.input = function(_prompt, default)
					vim.g.input_default = default
					return default
				end
			end)
			n.command("MemoSaveAsNote")

			eq(vim.env.NOTES_DIR .. "/todo.txt.asc", n.exec_lua("return vim.g.input_default"))
			eq(1, n.fn.filereadable(vim.env.NOTES_DIR .. "/todo.txt.asc"))
		end)

		it("creates subdirectories for nested note names", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "nested", "<Esc>")

			n.exec_lua("vim.fn.input = function() return 'projects/idea' end")
			n.command("MemoSaveAsNote")

			eq(1, n.fn.filereadable(vim.env.NOTES_DIR .. "/projects/idea.asc"))
		end)

		it("aborts when the note name is empty", function()
			n.command("edit " .. vim.fn.fnameescape(vim.env.NOTES_DIR .. "/random.txt"))

			n.exec_lua("vim.fn.input = function() return '' end")
			local result = n.exec_lua("return { pcall(function() return require('memo.save_as_note').create() end) }")

			ok(result[1])
			ok(not result[2])
			eq(vim.env.NOTES_DIR .. "/random.txt", n.api.nvim_buf_get_name(0))
		end)

		it("refuses to overwrite when user declines", function()
			local existing = vim.env.NOTES_DIR .. "/occupied.gpg"
			helpers.encrypt_file(existing, "old content\n")

			n.command("edit " .. vim.fn.fnameescape(vim.env.NOTES_DIR .. "/random.txt"))
			n.feed("i", "new content", "<Esc>")

			n.exec_lua("vim.fn.input = function() return 'occupied.gpg' end")
			n.exec_lua("vim.fn.confirm = function() return 2 end")
			local result = n.exec_lua("return { pcall(function() return require('memo.save_as_note').create() end) }")

			ok(result[1])
			ok(not result[2])

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			ok(assert(decrypted.stdout):find("old content") ~= nil)
		end)

		it("keeps the original note when overwrite fails during encryption", function()
			local existing = vim.env.NOTES_DIR .. "/backup-test.gpg"
			helpers.encrypt_file(existing, "original content\n")

			n.command("edit " .. vim.fn.fnameescape(vim.env.NOTES_DIR .. "/random.txt"))
			n.feed("i", "new content that fails encryption", "<Esc>")

			n.exec_lua("vim.fn.input = function() return 'backup-test.gpg' end")
			n.exec_lua("vim.fn.confirm = function() return 1 end")
			n.exec_lua(function(...)
				local crypto = require("memo.crypto")
				crypto.encrypt_from_stdin = function()
					return nil, "encryption failed"
				end
			end)

			local result = n.exec_lua("return { pcall(function() return require('memo.save_as_note').create() end) }")

			ok(result[1])
			ok(not result[2])

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			ok(assert(decrypted.stdout):find("original content") ~= nil)
		end)

		it("overwrites when user confirms", function()
			local existing = vim.env.NOTES_DIR .. "/occupied.gpg"
			helpers.encrypt_file(existing, "old content\n")

			n.command("edit " .. vim.fn.fnameescape(vim.env.NOTES_DIR .. "/random.txt"))
			n.feed("i", "new content", "<Esc>")

			n.exec_lua("vim.fn.input = function() return 'occupied.gpg' end")
			n.exec_lua("vim.fn.confirm = function() return 1 end")
			local result = n.exec_lua("return { pcall(function() return require('memo.save_as_note').create() end) }")

			ok(result[1])
			ok(result[2])

			-- The note is written where it already is, not next to it.
			eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/occupied.asc"))

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			ok(assert(decrypted.stdout):find("new content") ~= nil)
		end)

		it("refuses an absolute path outside the notes dir", function()
			n.command("edit " .. vim.fn.fnameescape(vim.env.NOTES_DIR .. "/random.txt"))

			n.exec_lua("vim.fn.input = function() return vim.env.HOME .. '/outside.gpg' end")
			local result = n.exec_lua("return { pcall(function() return require('memo.save_as_note').create() end) }")

			ok(result[1])
			ok(not result[2])
			eq(0, n.fn.filereadable(vim.env.HOME .. "/outside.gpg"))
			eq(vim.env.NOTES_DIR .. "/random.txt", n.api.nvim_buf_get_name(0))
		end)

		it("refuses a relative path escaping the notes dir", function()
			n.command("edit " .. vim.fn.fnameescape(vim.env.NOTES_DIR .. "/random.txt"))

			n.exec_lua("vim.fn.input = function() return '../escape.gpg' end")
			local result = n.exec_lua("return { pcall(function() return require('memo.save_as_note').create() end) }")

			ok(result[1])
			ok(not result[2])
			eq(0, n.fn.filereadable(vim.env.HOME .. "/escape.gpg"))
		end)

		it("saves whole lines from a characterwise visual range via the user command", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.api.nvim_buf_set_lines(0, 0, -1, false, {
				"alpha beta gamma",
				"delta epsilon",
			})

			n.api.nvim_win_set_cursor(0, { 1, 6 })
			n.command("normal! v")
			n.api.nvim_win_set_cursor(0, { 1, 9 })

			n.exec_lua("vim.fn.input = function() return 'visual' end")
			n.feed(":", "MemoSaveAsNote", "<CR>")

			local note = vim.env.NOTES_DIR .. "/visual.asc"
			eq(1, n.fn.filereadable(note))

			local result = helpers.decrypt_file(note)
			eq(0, result.code)
			eq("alpha beta gamma\n", result.stdout)
		end)

		it("saves only the visual selection when called during visual mode", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.api.nvim_buf_set_lines(0, 0, -1, false, {
				"alpha beta gamma",
				"delta epsilon",
			})

			n.api.nvim_win_set_cursor(0, { 1, 6 })
			n.command("normal! v")
			n.api.nvim_win_set_cursor(0, { 1, 9 })

			n.exec_lua("vim.fn.input = function() return 'direct' end")
			local result = n.exec_lua("return { pcall(function() return require('memo.save_as_note').create() end) }")

			ok(result[1])
			ok(result[2])

			local note = vim.env.NOTES_DIR .. "/direct.asc"
			eq(1, n.fn.filereadable(note))

			local decrypted = helpers.decrypt_file(note)
			eq(0, decrypted.code)
			ok(assert(decrypted.stdout):find("beta") ~= nil)
			ok(assert(decrypted.stdout):find("alpha") == nil)
		end)

		it("saves the linewise visual selection via the user command", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.api.nvim_buf_set_lines(0, 0, -1, false, {
				"alpha",
				"beta",
				"gamma",
				"delta",
			})

			n.api.nvim_win_set_cursor(0, { 2, 0 })
			n.command("normal! V")
			n.api.nvim_win_set_cursor(0, { 3, 4 })

			n.exec_lua("vim.fn.input = function() return 'visual-lines' end")
			n.feed(":", "MemoSaveAsNote", "<CR>")

			local note = vim.env.NOTES_DIR .. "/visual-lines.asc"
			eq(1, n.fn.filereadable(note))

			local result = helpers.decrypt_file(note)
			eq(0, result.code)
			ok(assert(result.stdout):find("beta") ~= nil)
			ok(assert(result.stdout):find("gamma") ~= nil)
			ok(assert(result.stdout):find("alpha") == nil)
		end)
	end)

	describe("with a symmetric passphrase", function()
		local passphrase = "sym-pass"

		setup(function()
			helpers.setup_test_env()
			helpers.create_gpg_key("mock@example.com")
		end)

		teardown(function()
			helpers.cleanup_test_env()
		end)

		it("saves a buffer as a passphrase note when the passphrase mode is configured", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Symmetric content", "<Esc>")

			n.exec_lua(function(...)
				local passphrase_arg = ...
				vim.fn.input = function()
					return "sym"
				end
				require("memo.gpg").prompt_passphrase = function()
					return passphrase_arg
				end

				require("memo.save_as_note").create({ encryption = { mode = "passphrase" } })
			end, passphrase)

			local note = vim.env.NOTES_DIR .. "/sym.asc"
			eq(1, n.fn.filereadable(note))
			ok(helpers.is_symmetric_file(note))

			local result = helpers.decrypt_symmetric_file(note, passphrase)
			eq("Symmetric content", vim.trim(result.stdout or ""))
		end)

		it("prompts for the passphrase twice when it creates a passphrase note", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Symmetric content", "<Esc>")

			n.exec_lua(function(...)
				vim.g.memo_passphrase_prompts = 0
				local gpg = require("memo.gpg")

				gpg.prompt_passphrase = function()
					vim.g.memo_passphrase_prompts = vim.g.memo_passphrase_prompts + 1
					return "sym-pass"
				end

				vim.fn.input = function()
					return "sym"
				end
			end)

			n.exec_lua(function(...)
				vim.fn.input = function()
					return "sym-twice"
				end
			end)

			n.exec_lua([[return  require("memo.save_as_note").create({ encryption = { mode = "passphrase" } }) ]])

			eq(2, n.exec_lua([[return  vim.g.memo_passphrase_prompts ]]))
			ok(helpers.is_symmetric_file(vim.env.NOTES_DIR .. "/sym-twice.asc"))
		end)

		it("does not create the note when the confirmation does not match", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Never written", "<Esc>")

			n.exec_lua(function(...)
				local answers = { "first answer", "second answer" }
				vim.g.memo_passphrase_prompts = 0
				local gpg = require("memo.gpg")

				gpg.prompt_passphrase = function()
					vim.g.memo_passphrase_prompts = vim.g.memo_passphrase_prompts + 1
					return answers[vim.g.memo_passphrase_prompts]
				end

				vim.fn.input = function()
					return "mismatch"
				end
			end)

			n.exec_lua([[return  require("memo.save_as_note").create({ encryption = { mode = "passphrase" } }) ]])

			eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/mismatch.asc"))
			ok(n.exec_capture("messages"):find("the passphrases do not match") ~= nil)
		end)

		it("takes the mode as a command argument", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Symmetric content", "<Esc>")

			n.exec_lua(function(...)
				vim.fn.input = function()
					return "cmd-sym"
				end
				require("memo.gpg").prompt_passphrase = function()
					return "sym-pass"
				end
			end)
			n.command([[MemoSaveAsNote passphrase]])

			local note = vim.env.NOTES_DIR .. "/cmd-sym.asc"
			eq(1, n.fn.filereadable(note))
			ok(helpers.is_symmetric_file(note))
		end)

		it("encrypts to the key when the command is given no mode", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Key content", "<Esc>")

			n.exec_lua(function(...)
				vim.fn.input = function()
					return "cmd-key"
				end
			end)
			n.command([[MemoSaveAsNote]])

			local note = vim.env.NOTES_DIR .. "/cmd-key.asc"
			eq(1, n.fn.filereadable(note))
			ok(not helpers.is_symmetric_file(note))
		end)

		it("rejects anything that is not a mode", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Never written", "<Esc>")

			n.exec_lua([[pcall(vim.cmd, "MemoSaveAsNote bogus")]])

			eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/bogus.asc"))
			ok(n.exec_capture("messages"):find([[expected passphrase or key, got "bogus"]]) ~= nil)
		end)

		it("encrypts to the key when the symmetric mode is not configured", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Key content", "<Esc>")

			n.exec_lua("vim.fn.input = function() return 'keyed' end")
			n.command("MemoSaveAsNote")

			local note = vim.env.NOTES_DIR .. "/keyed.asc"
			ok(not helpers.is_symmetric_file(note))
		end)

		it("saves nothing when the passphrase prompt is dismissed", function()
			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "Never written", "<Esc>")

			n.exec_lua(function(...)
				vim.fn.input = function()
					return "dismissed"
				end
				require("memo.gpg").prompt_passphrase = function()
					return ""
				end
			end)

			local saved =
				n.exec_lua([[return  require("memo.save_as_note").create({ encryption = { mode = "passphrase" } }) ]])

			ok(not saved)
			eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/dismissed.asc"))
		end)

		it("keeps the existing passphrase note when the overwrite prompt is dismissed", function()
			local existing = vim.env.NOTES_DIR .. "/occupied-sym.asc"
			eq(0, helpers.encrypt_symmetric_file(existing, "old content\n", passphrase).code)
			local before = vim.fn.readfile(existing, "b")

			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "new content", "<Esc>")

			n.exec_lua("vim.fn.input = function() return 'occupied-sym' end")
			n.exec_lua("vim.fn.confirm = function() return 1 end")
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return ""
				end
			end)

			local result = n.exec_lua(
				[[return { pcall(function() return require("memo.save_as_note").create({ encryption = { mode = 'passphrase' } }) end) }]]
			)

			ok(result[1])
			ok(not result[2])

			-- The note is untouched, still decryptable with its passphrase.
			eq(before, vim.fn.readfile(existing, "b"))

			local decrypted = helpers.decrypt_symmetric_file(existing, passphrase)
			eq(0, decrypted.code)
			eq("old content", vim.trim(decrypted.stdout or ""))
		end)

		it("prompts for passphrase confirmation when overwriting a passphrase note", function()
			local existing = vim.env.NOTES_DIR .. "/overwrite-sym.asc"
			eq(0, helpers.encrypt_symmetric_file(existing, "old content\n", passphrase).code)

			local source = vim.env.NOTES_DIR .. "/random.txt"
			n.command("edit " .. vim.fn.fnameescape(source))
			n.feed("i", "new overwrite content", "<Esc>")

			n.exec_lua("vim.fn.input = function() return 'overwrite-sym' end")
			n.exec_lua("vim.fn.confirm = function() return 1 end")

			n.exec_lua(function(...)
				vim.g.memo_overwrite_passphrase_prompts = 0
				local gpg = require("memo.gpg")
				gpg.prompt_passphrase = function()
					vim.g.memo_overwrite_passphrase_prompts = vim.g.memo_overwrite_passphrase_prompts + 1
					return "sym-pass"
				end
			end)

			local result = n.exec_lua(
				[[return { pcall(function() return require("memo.save_as_note").create({ encryption = { mode = 'passphrase' } }) end) }]]
			)

			ok(result[1])
			ok(result[2])

			-- Should prompt twice: once for initial passphrase, once for confirmation
			eq(2, n.exec_lua([[return  vim.g.memo_overwrite_passphrase_prompts ]]))

			local decrypted = helpers.decrypt_symmetric_file(existing, "sym-pass")
			eq(0, decrypted.code)
			eq("new overwrite content", vim.trim(decrypted.stdout or ""))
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

		it("saves a plain buffer when gpg key has password", function()
			n.command("edit " .. vim.fn.fnameescape(vim.env.NOTES_DIR .. "/random.txt"))
			n.feed("i", "Secret plain content", "<Esc>")

			helpers.cache_gpg_password(gpg_key_password)
			n.exec_lua("vim.fn.input = function() return 'pw-plain' end")
			n.command("MemoSaveAsNote")

			local note = vim.env.NOTES_DIR .. "/pw-plain.asc"
			eq(1, n.fn.filereadable(note))
			eq(vim.env.NOTES_DIR .. "/random.txt", n.api.nvim_buf_get_name(0))

			local result = helpers.decrypt_file(note)
			eq(0, result.code)
			ok(assert(result.stdout):find("Secret plain content") ~= nil)
		end)
	end)
end)
