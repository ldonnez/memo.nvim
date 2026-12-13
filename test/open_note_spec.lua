local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, setup, teardown = t.describe, t.it, t.before_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok

describe("open_note", function()
	local gpg_key_password = "test"

	before_each(function()
		helpers.restart(n)
		-- Load tested plugin
		n.exec_lua([[ M = require('memo.open_note') ]])
	end)

	describe("with gpg key with password", function()
		setup(function()
			helpers.setup_test_env()
			helpers.create_gpg_key("mock@example.com", gpg_key_password)
			helpers.cache_gpg_password(gpg_key_password)
		end)

		teardown(function()
			helpers.cleanup_test_env()
		end)

		it("opens an existing note", function()
			local note = vim.env.NOTES_DIR .. "/existing.md.gpg"
			helpers.encrypt_file(note, "Decrypted content\n")

			ok(n.exec_lua([[return  require("memo.open_note").open({ path = "existing.md.gpg" }) ]]) == true)
			eq(note, n.api.nvim_buf_get_name(0))
			ok(not n.exec_lua("return vim.bo.swapfile"))
			ok(not n.exec_lua("return vim.bo.undofile"))

			-- Decryption is async, so the buffer is empty for a moment.
			t.retry(nil, 5000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)
			eq({ "Decrypted content" }, lines)
		end)

		it("opens a note by its .gpg path", function()
			local note = vim.env.NOTES_DIR .. "/by-extension.gpg"
			helpers.encrypt_file(note, "By extension\n")

			ok(n.exec_lua([[return  require("memo.open_note").open({ path = "by-extension.gpg" }) ]]) == true)
			eq(note, n.api.nvim_buf_get_name(0))
		end)

		it("opens a note by its .asc path", function()
			local note = vim.env.NOTES_DIR .. "/by-asc.asc"
			helpers.encrypt_file(note, "By asc\n")

			ok(n.exec_lua([[return  require("memo.open_note").open({ path = "by-asc.asc" }) ]]) == true)
			eq(note, n.api.nvim_buf_get_name(0))
		end)

		it("finds a note written with the other extension", function()
			local note = vim.env.NOTES_DIR .. "/legacy.md.gpg"
			helpers.encrypt_file(note, "Legacy\n")

			ok(n.exec_lua([[return  require("memo.open_note").open({ path = "legacy.md.gpg" }) ]]) == true)
			eq(note, n.api.nvim_buf_get_name(0))
		end)

		it("opens a note nested in a subdirectory", function()
			local note = vim.env.NOTES_DIR .. "/journals/2026-01-01.md.gpg"
			vim.fn.mkdir(vim.env.NOTES_DIR .. "/journals", "p")
			helpers.encrypt_file(note, "Journal entry\n")

			ok(n.exec_lua([[return  require("memo.open_note").open({ path = "journals/2026-01-01.md.gpg" }) ]]) == true)
			eq(note, n.api.nvim_buf_get_name(0))
		end)

		it("opens the note in a configured split", function()
			helpers.encrypt_file(vim.env.NOTES_DIR .. "/split.md.gpg", "Split note\n")

			local wins = #n.api.nvim_list_wins()

			ok(
				n.exec_lua(
					[[return  require("memo.open_note").open({ path = "split.md.gpg", window = { split = "vsplit" } }) ]]
				) == true
			)

			eq(wins + 1, #n.api.nvim_list_wins())
			eq(vim.env.NOTES_DIR .. "/split.md.gpg", n.api.nvim_buf_get_name(0))
		end)

		it("keeps the current window when no window config is given", function()
			helpers.encrypt_file(vim.env.NOTES_DIR .. "/current.md.gpg", "Current window\n")

			local wins = #n.api.nvim_list_wins()

			ok(n.exec_lua([[return  require("memo.open_note").open({ path = "current.md.gpg" }) ]]) == true)
			eq(wins, #n.api.nvim_list_wins())
		end)

		it("reuses the buffer when the note is already open", function()
			helpers.encrypt_file(vim.env.NOTES_DIR .. "/reused.md.gpg", "Reused\n")

			n.exec_lua([[return  require("memo.open_note").open({ path = "reused.md.gpg" }) ]])
			local bufnr = n.api.nvim_get_current_buf()

			ok(n.exec_lua([[return  require("memo.open_note").open({ path = "reused.md.gpg" }) ]]) == true)
			eq(bufnr, n.api.nvim_get_current_buf())
		end)

		it("opens the default refile target when no path is given", function()
			helpers.encrypt_file(vim.env.NOTES_DIR .. "/inbox.md.gpg", "Inbox\n")

			n.exec_lua(function(...)
				vim.g.memo_default_refile_target = "inbox.md.gpg"
				require("memo.config").setup()
				require("memo.open_note").open()
			end)

			eq(vim.env.NOTES_DIR .. "/inbox.md.gpg", n.api.nvim_buf_get_name(0))
		end)

		it("opens vim.g.memo_default_refile_target when no path is given", function()
			helpers.encrypt_file(vim.env.NOTES_DIR .. "/quick.gpg", "Quick\n")

			n.exec_lua(function(...)
				vim.g.memo_default_refile_target = "quick.gpg"
				require("memo.config").setup()
				require("memo.open_note").open()
			end)

			eq(vim.env.NOTES_DIR .. "/quick.gpg", n.api.nvim_buf_get_name(0))
		end)

		it("errors when no path is given and the default is empty", function()
			n.exec_lua(function(...)
				vim.g.memo_default_refile_target = ""
				require("memo.config").setup()
				require("memo.open_note").open()
			end)

			ok(n.exec_capture("messages"):find("MemoOpen: a note path is required", 1, true) ~= nil)
		end)

		it("errors when the path is outside the notes dir", function()
			local outside = vim.env.HOME .. "/outside.md"

			ok(not n.exec_lua([[return  require("memo.open_note").open({ path = ... }) ]], outside))
			ok(n.exec_capture("messages"):find("note path must be inside the notes directory", 1, true) ~= nil)
		end)

		it("errors when the note does not exist", function()
			ok(not n.exec_lua([[return  require("memo.open_note").open({ path = "missing.md" }) ]]))
			ok(n.exec_capture("messages"):find("note not found", 1, true) ~= nil)
			eq("", n.api.nvim_buf_get_name(0))
		end)
	end)
end)
