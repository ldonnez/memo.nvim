local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, setup, teardown = t.describe, t.it, t.before_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok

describe("archive", function()
	setup(function()
		helpers.setup_test_env()
		helpers.create_gpg_key("archive-integration@example.com")
	end)

	teardown(function()
		helpers.cleanup_test_env()
	end)

	before_each(function()
		local notes_dir = assert(vim.env.NOTES_DIR)
		vim.fn.delete(notes_dir, "rf")
		vim.fn.mkdir(notes_dir, "p")

		helpers.restart(n)

		n.exec_lua(function()
			vim.g.memo_notes_dir = vim.env.NOTES_DIR
			require("memo.config").setup()
		end)
	end)

	local function path(name)
		return assert(vim.env.NOTES_DIR) .. "/" .. name
	end

	local function archive_lines(name, passphrase)
		local result = passphrase and helpers.decrypt_symmetric_file(path(name), passphrase)
			or helpers.decrypt_file(path(name))
		eq(0, result.code)

		local lines = vim.split(assert(result.stdout), "\n", { plain = true })

		if lines[#lines] == "" then
			table.remove(lines)
		end

		return lines
	end

	local function encrypt_archive(name, content)
		local result = helpers.encrypt_file(path(name), content)
		eq(0, result.code)
	end

	local function buffer(name, lines)
		return n.exec_lua(function(buffer_name, buffer_lines)
			local bufnr = vim.api.nvim_create_buf(true, false)
			vim.api.nvim_buf_set_name(bufnr, buffer_name)
			vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, buffer_lines)
			vim.api.nvim_set_current_buf(bufnr)
			return bufnr
		end, path(name), lines)
	end

	it("refuses to archive an unnamed buffer", function()
		n.exec_lua(function()
			vim.cmd("cd " .. vim.fn.fnameescape(assert(vim.env.NOTES_DIR)))
			local bufnr = vim.api.nvim_create_buf(true, false)
			vim.api.nvim_set_current_buf(bufnr)
			vim.bo[bufnr].modifiable = true
			vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "archive me" })
		end)

		ok(not n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })"))
		eq({ "archive me" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
		eq(0, vim.fn.filereadable(path("note.archive.md.asc")))
	end)

	it("refuses to archive a directory buffer", function()
		n.exec_lua(function()
			local bufnr = vim.api.nvim_create_buf(true, false)
			vim.api.nvim_buf_set_name(bufnr, assert(vim.env.NOTES_DIR))
			vim.api.nvim_set_current_buf(bufnr)
			vim.bo[bufnr].modifiable = true
			vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "archive me" })
		end)

		ok(not n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })"))
		eq({ "archive me" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
	end)

	it("moves selected lines to an encrypted companion archive and preserves their order", function()
		local bufnr = buffer("note.md", { "# Note", "keep this", "archive one", "archive two", "keep this too" })

		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 3, line2 = 4 })") == true)
		eq({ "# Note", "keep this", "keep this too" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))

		local archived = archive_lines("note.archive.md.asc")
		ok(vim.tbl_contains(archived, "archive one"))
		ok(vim.tbl_contains(archived, "archive two"))
		eq({ "archive one", "archive two" }, archived)
	end)

	it("archives notes in the configured directory while preserving their relative paths", function()
		n.exec_lua(function()
			vim.g.memo_archive_dir = ".archive/../.archive"
			require("memo.config").setup()
			require("memo.message").info = function(fmt, ...)
				vim.g.archive_message = fmt:format(...)
			end
		end)
		local bufnr = buffer("projects/plan.md.asc", { "keep", "archive me" })
		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 2, line2 = 2 })") == true)
		eq(1, vim.fn.filereadable(path(".archive/projects/plan.archive.md.asc")))
		eq(0, vim.fn.filereadable(path("projects/plan.archive.md.asc")))
		eq({ "keep" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))

		buffer("note.md", { "archive me" })

		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)
		eq("Archived lines to " .. path(".archive/note.archive.md.asc"), n.exec_lua("return vim.g.archive_message"))
	end)

	it("keeps same-named notes in separate directories in separate archives", function()
		n.exec_lua(function()
			vim.g.memo_archive_dir = "archive"
			require("memo.config").setup()
		end)
		buffer("projects/plan.md", { "project archive" })
		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)
		buffer("personal/plan.md", { "personal archive" })
		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)
		eq({ "project archive" }, archive_lines("archive/projects/plan.archive.md.asc"))
		eq({ "personal archive" }, archive_lines("archive/personal/plan.archive.md.asc"))
	end)

	it("rejects an archive directory outside the notes directory", function()
		n.exec_lua(function()
			vim.g.memo_archive_dir = "../outside"
			require("memo.config").setup()
		end)
		local bufnr = buffer("note.md", { "archive me" })
		ok(not n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })"))
		eq({ "archive me" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
		eq(0, vim.fn.filereadable(path("note.archive.md.asc")))
	end)

	it("uses a custom template and inserts archived lines at its cursor marker", function()
		local bufnr = buffer("note.md", { "# Note", "archive me", "keep me" })

		ok(n.exec_lua(function()
			return require("memo.archive").archive({
				range = 1,
				line1 = 2,
				line2 = 2,
				template = "## Archived ${date:%Y-%m-%d}\nSource: ${filename}\n\n- ${cursor}",
			})
		end) == true)

		local archived = archive_lines("note.archive.md.asc")
		eq("## Archived " .. os.date("%Y-%m-%d"), archived[1])
		eq("Source: note.md", archived[2])
		eq("- archive me", archived[4])
		eq({ "# Note", "keep me" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
	end)

	it("keeps one blank line between repeated templated archive entries", function()
		local bufnr = buffer("inbox.md", { "first archived entry" })
		local template = "\n---\n\nArchived ${date:%Y-%m-%d}\nSource: ${filename}\n\n${cursor}"

		ok(
			n.exec_lua(
				"return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1, template = ... })",
				template
			) == true
		)

		n.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "second archived entry" })
		ok(
			n.exec_lua(
				"return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1, template = ... })",
				template
			) == true
		)

		eq({
			"",
			"---",
			"",
			"Archived " .. os.date("%Y-%m-%d"),
			"Source: inbox.md",
			"",
			"first archived entry",
			"",
			"---",
			"",
			"Archived " .. os.date("%Y-%m-%d"),
			"Source: inbox.md",
			"",
			"second archived entry",
		}, archive_lines("inbox.archive.md.asc"))
	end)

	it("appends archived lines when a custom template has no cursor marker", function()
		buffer("note.md", { "archive me" })

		ok(n.exec_lua(function()
			return require("memo.archive").archive({
				range = 1,
				line1 = 1,
				line2 = 1,
				template = "## Archived\n",
			})
		end) == true)

		eq({ "## Archived", "", "archive me" }, archive_lines("note.archive.md.asc"))
	end)

	it("treats an empty template as raw archived lines", function()
		buffer("note.md", { "archive me" })

		ok(
			n.exec_lua([[return require("memo.archive").archive({ range = 1, line1 = 1, line2 = 1, template = "" })]])
				== true
		)

		eq({ "archive me" }, archive_lines("note.archive.md.asc"))
	end)

	it("refuses to archive when the source buffer is not modifiable", function()
		local bufnr = buffer("note.md", { "archive me" })
		n.api.nvim_set_option_value("modifiable", false, { buf = bufnr })

		ok(not n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })"))
		eq({ "archive me" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
		eq(0, vim.fn.filereadable(path("note.archive.md.asc")))
	end)

	it("restores the archive when the source changes during the write", function()
		local bufnr = buffer("note.md", { "keep", "archive me" })

		n.exec_lua(function(source_bufnr)
			local crypto = require("memo.crypto")
			local encrypt = crypto.encrypt_from_stdin
			crypto.encrypt_from_stdin = function(target, lines, archive_bufnr, opts)
				local success, err = encrypt(target, lines, archive_bufnr, opts)
				vim.api.nvim_buf_set_lines(source_bufnr, 0, -1, false, { "changed during write" })
				return success, err
			end
		end, bufnr)

		ok(not n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 2, line2 = 2 })"))
		eq({ "changed during write" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
		eq(0, vim.fn.filereadable(path("note.archive.md.asc")))
	end)

	it("archives only the active character-wise selection", function()
		local bufnr = buffer("note.md", { "keep archive word tail" })

		n.exec_lua(function()
			vim.api.nvim_win_set_cursor(0, { 1, 5 })
			vim.keymap.set("x", "<leader>ma", function()
				require("memo.archive").archive()
			end)
			vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("v6l<leader>ma", true, false, true), "xt", false)
		end)

		eq({ "keep  word tail" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
		eq("n", n.exec_lua("return vim.fn.mode()"))
		local archived = archive_lines("note.archive.md.asc")
		ok(vim.tbl_contains(archived, "archive"))
		ok(not vim.tbl_contains(archived, "keep archive word tail"))
	end)

	it("archives the active visual selection when called without options", function()
		local bufnr = buffer("note.md", { "keep", "archive one", "archive two", "keep too" })

		n.exec_lua(function()
			vim.keymap.set("x", "<leader>ma", function()
				require("memo.archive").archive()
			end)
			vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("jVj<leader>ma", true, false, true), "xt", false)
		end)

		eq({ "keep", "keep too" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
		eq("n", n.exec_lua("return vim.fn.mode()"))
		local archived = archive_lines("note.archive.md.asc")
		ok(vim.tbl_contains(archived, "archive one"))
		ok(vim.tbl_contains(archived, "archive two"))
	end)

	it("encrypts archives for plaintext notes and preserves the content extension", function()
		buffer("note.txt", { "archive me" })

		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)
		eq(1, vim.fn.filereadable(path("note.archive.txt.asc")))
		ok(not helpers.is_symmetric_file(path("note.archive.txt.asc")))
	end)

	it("appends entries without overwriting an existing archive", function()
		local bufnr = buffer("note.md", { "first", "second" })
		encrypt_archive("note.archive.md.asc", "older entry\n")

		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)

		local archived = archive_lines("note.archive.md.asc")
		eq({ "older entry", "", "first" }, archived)
		eq({ "second" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
	end)

	it("aborts cleanly when decrypting an existing archive is cancelled", function()
		local bufnr = buffer("note.md", { "keep", "archive me" })
		encrypt_archive("note.archive.md.asc", "older entry\n")
		n.exec_lua(function()
			require("memo.crypto").decrypt_to_stdout = function()
				return nil, nil
			end
		end)

		ok(not n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 2, line2 = 2 })"))
		eq({ "keep", "archive me" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
		eq({ "older entry" }, archive_lines("note.archive.md.asc"))
	end)

	it("uses the source buffer for archive passphrase caching", function()
		local bufnr = buffer("note.md", { "keep", "archive me" })
		local passphrase = "archive-integration-passphrase"
		helpers.encrypt_symmetric_file(path("note.archive.md.asc"), "older entry\n", passphrase)
		n.exec_lua(function(source_bufnr)
			vim.b[source_bufnr].memo_symmetric_passphrase = "archive-integration-passphrase"
		end, bufnr)

		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 2, line2 = 2 })") == true)
		eq({ "older entry", "", "archive me" }, archive_lines("note.archive.md.asc", passphrase))
		eq(passphrase, n.exec_lua("local bufnr = ...; return vim.b[bufnr].memo_symmetric_passphrase", bufnr))
	end)

	it("appends selected text as-is when no template is given", function()
		buffer("note.md", { "archive one" })

		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)

		eq({ "archive one" }, archive_lines("note.archive.md.asc"))
	end)

	it("does not remove source lines when the archive cannot be written", function()
		local bufnr = buffer("note.md", { "keep", "archive me" })
		vim.fn.mkdir(path("note.archive.md.asc"), "p")

		ok(not n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 2, line2 = 2 })"))
		eq({ "keep", "archive me" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
	end)

	it("treats an explicit line range as linewise after a blockwise selection", function()
		local bufnr = buffer("note.md", { "keep one", "archive one", "archive two", "keep two" })

		n.exec_lua(function()
			vim.api.nvim_win_set_cursor(0, { 2, 0 })
			vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-v>j<Esc>", true, false, true), "xt", false)
		end)

		eq(string.char(22), n.exec_lua("return vim.fn.visualmode()"))
		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 2, line2 = 3 })") == true)
		eq({ "keep one", "keep two" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))

		local archived = archive_lines("note.archive.md.asc")
		ok(vim.tbl_contains(archived, "archive one"))
		ok(vim.tbl_contains(archived, "archive two"))
		ok(not vim.tbl_contains(archived, "keep one"))
	end)

	it("removes a partial new archive when encryption raises", function()
		local bufnr = buffer("note.md", { "keep", "archive me" })

		n.exec_lua(function()
			local crypto = require("memo.crypto")
			crypto.encrypt_from_stdin = function(target)
				vim.fn.writefile({ "partial ciphertext" }, target)
				error("simulated encryption failure")
			end
		end)

		n.exec_lua(function()
			local success = pcall(function()
				require("memo.archive").archive({ range = 1, line1 = 2, line2 = 2 })
			end)
			assert(not success)
		end)
		eq(0, vim.fn.filereadable(path("note.archive.md.asc")))
		eq({ "keep", "archive me" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
	end)

	it("restores an existing archive when encryption raises", function()
		local bufnr = buffer("note.md", { "keep", "archive me" })
		encrypt_archive("note.archive.md.asc", "original archive\n")

		n.exec_lua(function()
			local crypto = require("memo.crypto")
			crypto.encrypt_from_stdin = function(target)
				vim.fn.writefile({ "partial ciphertext" }, target)
				error("simulated encryption failure")
			end
		end)

		n.exec_lua(function()
			local success = pcall(function()
				require("memo.archive").archive({ range = 1, line1 = 2, line2 = 2 })
			end)
			assert(not success)
		end)
		eq({ "original archive" }, archive_lines("note.archive.md.asc"))
		eq({ "keep", "archive me" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
	end)

	it("refuses to archive a buffer outside the notes directory", function()
		local bufnr = n.exec_lua(function()
			local outside_bufnr = vim.api.nvim_create_buf(true, false)
			vim.api.nvim_buf_set_name(outside_bufnr, vim.env.HOME .. "/outside.md")
			vim.api.nvim_buf_set_lines(outside_bufnr, 0, -1, false, { "keep", "archive me" })
			vim.api.nvim_set_current_buf(outside_bufnr)
			return outside_bufnr
		end)

		ok(not n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 2, line2 = 2 })"))
		eq({ "keep", "archive me" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
		eq(0, vim.fn.filereadable(vim.env.HOME .. "/outside.archive.md.asc"))
	end)

	it("uses the existing crypto API for encrypted archives", function()
		local bufnr = buffer("note.md.asc", { "keep", "archive me" })

		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 2, line2 = 2 })") == true)
		eq("archive me", archive_lines("note.archive.md.asc")[1])
		eq({ "keep" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
	end)

	it("encrypts and decrypts a key-encrypted archive across multiple appends", function()
		local bufnr = buffer("note.md", { "first archived entry" })

		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)
		n.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "second archived entry" })
		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)

		local decrypted = helpers.decrypt_file(path("note.archive.md.asc"))

		eq(0, decrypted.code)
		ok(not helpers.is_symmetric_file(path("note.archive.md.asc")))
		local stdout = assert(decrypted.stdout)
		ok(stdout:find("first archived entry", 1, true) ~= nil)
		ok(stdout:find("second archived entry", 1, true) ~= nil)
	end)

	it("preserves symmetric encryption when appending to an archive", function()
		local passphrase = "archive-integration-passphrase"
		helpers.encrypt_symmetric_file(path("note.md.asc"), "source note", passphrase)
		local bufnr = buffer("note.md.asc", { "first archived entry" })

		n.exec_lua(function()
			require("memo.gpg").prompt_passphrase = function()
				return "archive-integration-passphrase"
			end
		end)

		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)
		n.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "second archived entry" })
		ok(n.exec_lua("return require('memo.archive').archive({ range = 1, line1 = 1, line2 = 1 })") == true)

		local archive = path("note.archive.md.asc")
		local decrypted = helpers.decrypt_symmetric_file(archive, passphrase)

		eq(0, decrypted.code)
		ok(helpers.is_symmetric_file(archive))
		local stdout = assert(decrypted.stdout)
		ok(stdout:find("first archived entry", 1, true) ~= nil)
		ok(stdout:find("second archived entry", 1, true) ~= nil)
	end)

	it("restores the archive when removing the source selection fails", function()
		local bufnr = buffer("note.md", { "keep", "archive me" })
		encrypt_archive("note.archive.md.asc", "original archive\n")

		n.exec_lua(function()
			require("memo.selection").delete_selection = function()
				error("source deletion failed")
			end
			vim.g.archive_raised = not pcall(function()
				require("memo.archive").archive({ range = 1, line1 = 2, line2 = 2 })
			end)
		end)

		ok(n.exec_lua("return vim.g.archive_raised") == true)
		eq({ "original archive" }, archive_lines("note.archive.md.asc"))
		eq({ "keep", "archive me" }, n.api.nvim_buf_get_lines(bufnr, 0, -1, false))
	end)
end)
