local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, setup, teardown = t.describe, t.it, t.before_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok
local expect_events = t.expect_events

describe("refile", function()
	before_each(function()
		local notes_dir = assert(vim.env.NOTES_DIR)
		vim.fn.delete(notes_dir, "rf")
		vim.fn.mkdir(notes_dir, "p")

		helpers.restart(n)

		n.exec_lua(function(...)
			vim.g.memo_notes_dir = ...
			vim.g.memo_default_refile_target = "destination.md"
			require("memo.config").setup()

			require("memo.utils").prompt_note_path = function()
				return "destination.md"
			end
		end, vim.env.NOTES_DIR)
	end)

	local function note_lines(name, passphrase)
		local file = vim.fs.joinpath(assert(vim.env.NOTES_DIR), name)
		local result = passphrase and helpers.decrypt_symmetric_file(file, passphrase) or helpers.decrypt_file(file)
		eq(0, result.code)
		local lines = vim.split(assert(result.stdout), "\n", { plain = true })
		if lines[#lines] == "" then
			table.remove(lines)
		end
		return lines
	end

	local function encrypt_note(name, content)
		local file = vim.fs.joinpath(assert(vim.env.NOTES_DIR), name)
		local result = helpers.encrypt_file(file, content)
		eq(0, result.code)
	end

	setup(function()
		helpers.setup_test_env()
		helpers.create_gpg_key("refile-integration@example.com")
	end)

	teardown(function()
		helpers.cleanup_test_env()
	end)

	it("uses the target filetype and preserves the source filetype", function()
		local source = n.api.nvim_get_current_buf()
		local source_win = n.api.nvim_get_current_win()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "selected" })
		n.api.nvim_set_option_value("filetype", "lua", { buf = source })
		eq("lua", n.api.nvim_get_option_value("filetype", { buf = source }))

		n.exec_lua(function()
			vim.api.nvim_create_autocmd("BufReadPost", {
				callback = function(args)
					vim.bo[args.buf].filetype = "text"
				end,
			})
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1 })
		end)

		local refile_buf = n.api.nvim_get_current_buf()
		ok(n.api.nvim_get_current_win() ~= source_win)
		eq(source, n.api.nvim_win_get_buf(source_win))
		ok(refile_buf ~= source)
		eq("markdown", n.api.nvim_get_option_value("filetype", { buf = refile_buf }))
		eq("lua", n.api.nvim_get_option_value("filetype", { buf = source }))
		eq("MemoRefile://destination.md", n.api.nvim_buf_get_name(refile_buf))
	end)

	it("falls back to the source filetype for extensionless destinations", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_set_option_value("filetype", "lua", { buf = source })
		n.exec_lua([[ require("memo.config").refile_target = "destination" ]])

		n.exec_lua([[ require("memo.refile").create({ template = "${cursor}" }) ]])
		local buf = n.api.nvim_get_current_buf()
		eq("lua", n.api.nvim_get_option_value("filetype", { buf = buf }))

		n.api.nvim_buf_set_lines(buf, 0, -1, false, { "entry" })
		n.command("write")
	end)

	it("opens the refile window with the expected buffer options", function()
		helpers.track_autocmds(n, { "BufReadPre", "BufReadPost" })

		n.exec_lua(function(...)
			vim.o.undofile = true
			require("memo.refile").create({ template = "${cursor}" })
		end)

		local buf = n.api.nvim_get_current_buf()
		eq("acwrite", n.api.nvim_get_option_value("buftype", { buf = buf }))
		eq("wipe", n.api.nvim_get_option_value("bufhidden", { buf = buf }))
		ok(not n.api.nvim_get_option_value("swapfile", { buf = buf }))
		ok(not n.api.nvim_get_option_value("undofile", { buf = buf }))
		eq("utf-8", n.api.nvim_get_option_value("fileencoding", { buf = buf }))
		ok(not n.api.nvim_get_option_value("modified", { buf = buf }))
		expect_events({ "BufReadPre", "BufReadPost" }, helpers.autocmd_events(n), "read autocmds")
	end)

	it("prompts for a destination when the default target is empty", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "selected" })
		n.exec_lua(function(...)
			require("memo.config").refile_target = ""
			require("memo.utils").prompt_note_path = function(default_path)
				vim.g.memo_test_prompt_default = default_path
				return "destination.md"
			end
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, prompt_path = true })
		end)
		n.command("write")

		eq(vim.env.NOTES_DIR, n.exec_lua("return vim.g.memo_test_prompt_default"))
		eq({ "selected" }, note_lines("destination.md.asc"))
	end)

	it("uses an explicit path instead of the default or destination prompt", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_set_option_value("filetype", "lua", { buf = source })
		n.exec_lua(function(...)
			require("memo.utils").prompt_note_path = function()
				error("should not prompt")
			end
			require("memo.refile").create({
				path = "explicit.org",
				prompt_path = true,
				template = "${cursor}",
			})
		end)

		local buf = n.api.nvim_get_current_buf()
		eq("org", n.api.nvim_get_option_value("filetype", { buf = buf }))
		n.api.nvim_buf_set_lines(buf, 0, -1, false, { "entry" })
		n.command("write")

		eq({ "entry" }, note_lines("explicit.org.asc"))
		eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/destination.md.asc"))
	end)

	it("uses the source filetype when prompting for a destination", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_set_option_value("filetype", "lua", { buf = source })
		n.exec_lua(function(...)
			require("memo.utils").prompt_note_path = function()
				return "destination.org"
			end
			require("memo.refile").create({ template = "${cursor}", prompt_path = true })
		end)
		local buf = n.api.nvim_get_current_buf()
		eq("lua", n.api.nvim_get_option_value("filetype", { buf = buf }))

		n.api.nvim_buf_set_lines(buf, 0, -1, false, { "entry" })
		n.command("write")

		eq({ "entry" }, note_lines("destination.org.asc"))
	end)

	it("uses the notes directory as the destination prompt default", function()
		n.exec_lua(function(...)
			require("memo.utils").prompt_note_path = function(default_path)
				vim.g.memo_test_prompt_default = default_path
				return nil
			end
		end)
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "selected" })

		n.exec_lua([[ require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, prompt_path = true }) ]])
		n.command("write")

		eq(vim.env.NOTES_DIR .. "/destination.md", n.exec_lua("return vim.g.memo_test_prompt_default"))
	end)

	it("appends the selection and removes it from the source after writing", function()
		local source = n.api.nvim_get_current_buf()
		local source_win = n.api.nvim_get_current_win()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "before", "move me", "after" })

		encrypt_note("destination.md.asc", "existing\n")

		n.exec_lua(
			[[ require("memo.refile").create({ range = 1, line1 = 2, line2 = 2, remove_from_source = true, window = { split = "split" } }) ]]
		)
		n.command("write")

		eq({ "existing", "", "move me" }, note_lines("destination.md.asc"))
		eq({ "before", "after" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(source_win, n.api.nvim_get_current_win())
		eq(source, n.api.nvim_get_current_buf())
	end)

	it("creates a destination and moves edited content into it", function()
		local source = n.api.nvim_get_current_buf()
		local source_win = n.api.nvim_get_current_win()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "before", "selected", "after" })

		n.exec_lua([[ require("memo.refile").create({ range = 1, line1 = 2, line2 = 2, remove_from_source = true }) ]])
		n.api.nvim_buf_set_lines(n.api.nvim_get_current_buf(), 0, -1, false, { "edited", "content" })
		n.command("write")

		eq({ "edited", "content" }, note_lines("destination.md.asc"))
		eq({ "before", "after" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(source_win, n.api.nvim_get_current_win())
		eq(source, n.api.nvim_get_current_buf())
	end)

	it("inserts the selection into a template before refiling", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "move me" })

		n.exec_lua(function(...)
			require("memo.refile").create({
				range = 1,
				line1 = 1,
				line2 = 1,
				remove_from_source = true,
				template = "# ${date:%Y-%m-%d}\n\n- ${cursor}\n",
			})
		end)

		local refile_buf = n.api.nvim_get_current_buf()
		eq({ "# " .. os.date("%Y-%m-%d"), "", "- move me", "" }, n.api.nvim_buf_get_lines(refile_buf, 0, -1, false))
		eq({ 3, 8 }, n.api.nvim_win_get_cursor(0))

		n.command("write")

		eq({ "# " .. os.date("%Y-%m-%d"), "", "- move me", "" }, note_lines("destination.md.asc"))
		eq({ "" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
	end)

	it("creates a new entry without a selection", function()
		n.exec_lua([[ require("memo.refile").create({ template = "# ${date:%Y-%m-%d}\n\n${cursor}\n" }) ]])
		local buf = n.api.nvim_get_current_buf()
		eq({ "# " .. os.date("%Y-%m-%d"), "", "", "" }, n.api.nvim_buf_get_lines(buf, 0, -1, false))
		n.api.nvim_buf_set_lines(buf, 0, -1, false, { "New entry" })
		n.command("write")

		eq({ "New entry" }, note_lines("destination.md.asc"))
	end)

	it("reports no changes when an untouched template is written", function()
		n.exec_lua([[ require("memo.refile").create({ template = "draft\n\n${cursor}" }) ]])
		local buf = n.api.nvim_get_current_buf()

		n.command("write")

		eq("MemoRefile: no changes", n.exec_capture("messages"))
		eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/destination.md.asc"))
		ok(not n.api.nvim_buf_is_valid(buf))
	end)

	it("creates a new entry when the current buffer is the target", function()
		local target = vim.env.NOTES_DIR .. "/destination.md.asc"
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_name(source, target)
		n.exec_lua([[ require("memo.refile").create({ template = "${cursor}" }) ]])

		local refile_buf = n.api.nvim_get_current_buf()
		ok(refile_buf ~= source)
		n.api.nvim_buf_set_lines(refile_buf, 0, -1, false, { "new entry" })
		n.command("write")

		eq({ "new entry" }, note_lines("destination.md.asc"))
		eq(source, n.api.nvim_get_current_buf())
	end)

	it("does not move a selection into its source buffer", function()
		local target = vim.env.NOTES_DIR .. "/destination.md.asc"
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_name(source, target)
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		n.exec_lua([[ require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = true }) ]])
		n.command("write")

		eq({ "keep me" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(0, n.fn.filereadable(target))
	end)

	it("detects the source buffer through a non-normalized destination path", function()
		local target = vim.env.NOTES_DIR .. "/destination.md.asc"
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_name(source, target)
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		n.exec_lua(function(...)
			require("memo.utils").prompt_note_path = function()
				return "./destination.md"
			end
			require("memo.refile").create({
				range = 1,
				line1 = 1,
				line2 = 1,
				remove_from_source = true,
				prompt_path = true,
			})
		end)
		n.command("write")

		eq({ "keep me" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(0, n.fn.filereadable(target))
	end)

	it("prepends content when requested", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "move me" })
		encrypt_note("destination.md.asc", "existing\n")

		n.exec_lua([[ require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, prepend = true }) ]])
		n.command("write")

		eq({ "move me", "", "existing" }, note_lines("destination.md.asc"))
	end)

	it("copies the selection when remove_from_source is false", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "copy me" })

		n.exec_lua([[ require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = false }) ]])
		n.command("write")

		eq({ "copy me" }, note_lines("destination.md.asc"))
		eq({ "copy me" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
	end)

	it("uses passphrase encryption for a new destination when configured", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "move me" })

		n.exec_lua(function(...)
			require("memo.gpg").prompt_passphrase = function()
				return "refile-passphrase"
			end
			require("memo.refile").create({
				range = 1,
				line1 = 1,
				line2 = 1,
				encryption = { mode = "passphrase" },
			})
		end)
		n.command("write")

		eq({ "move me" }, note_lines("destination.md.asc", "refile-passphrase"))
	end)

	it("keeps the refile buffer when encryption is cancelled", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		n.exec_lua(function(...)
			require("memo.crypto").encrypt_from_stdin = function()
				return false
			end
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, encryption = { mode = "passphrase" } })
		end)

		local buf = n.api.nvim_get_current_buf()
		n.command("write")

		ok(n.api.nvim_buf_is_valid(buf))
		eq("", n.exec_capture("messages"))
		eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/destination.md.asc"))
	end)

	it("uses the configured target without prompting", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "move me" })

		n.exec_lua(function(...)
			require("memo.utils").prompt_note_path = function()
				error("should not prompt")
			end
			require("memo.config").refile_target = "nested/target.md"
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = true })
		end)

		n.command("write")

		eq({ "move me" }, note_lines("nested/target.md.asc"))
		eq({ "" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
	end)

	it("uses an absolute configured target without prompting", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "move me" })

		local destination = vim.env.NOTES_DIR .. "/absolute-target.md.asc"
		n.exec_lua(function(...)
			require("memo.utils").prompt_note_path = function()
				error("should not prompt")
			end
			require("memo.config").refile_target = ...
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = true })
		end, destination)

		n.command("write")

		eq({ "move me" }, note_lines("absolute-target.md.asc"))
		eq({ "" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
	end)

	it("does not write when the source buffer is not modifiable", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })
		n.exec_lua([[ vim.bo[vim.api.nvim_get_current_buf()].modifiable = false ]])

		n.exec_lua([[ require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = true }) ]])
		n.command("write")

		eq({ "keep me" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(0, vim.fn.filereadable(vim.env.NOTES_DIR .. "/destination.md.asc"))
	end)

	it("rejects a destination that is not a regular file", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })
		local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
		vim.fn.mkdir(destination, "p")

		n.exec_lua([[ require("memo.refile").create({ range = 1, line1 = 1, line2 = 1 }) ]])
		n.command("write")

		eq({ "keep me" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(1, vim.fn.isdirectory(destination))
	end)

	it("does not refile a stale selection when the source changes before writing", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		n.exec_lua([[ require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = true }) ]])
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "changed source" })
		n.command("write")

		eq({ "changed source" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(0, vim.fn.filereadable(vim.env.NOTES_DIR .. "/destination.md.asc"))
	end)

	it("keeps the source when it changes during the destination write", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		encrypt_note("destination.md.asc", "existing\n")

		n.exec_lua(function(source_bufnr)
			local crypto = require("memo.crypto")
			local encrypt = crypto.encrypt_from_stdin
			crypto.encrypt_from_stdin = function(path, lines, bufnr, opts)
				local success, err = encrypt(path, lines, bufnr, opts)
				vim.api.nvim_buf_set_lines(source_bufnr, 0, -1, false, { "changed during write" })
				return success, err
			end
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = true })
		end, source)
		n.command("write")

		eq({ "changed during write" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq({ "existing" }, note_lines("destination.md.asc"))
		eq("", n.fn.glob(vim.env.NOTES_DIR .. "/destination.md.memo-backup-*.asc"))
	end)

	it("reports an explicit warning when destination rollback fails", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		encrypt_note("destination.md.asc", "existing\n")

		n.exec_lua(function(source_bufnr)
			local rename = vim.uv.fs_rename
			vim.uv.fs_rename = function(from, to)
				if from:find(".memo-backup-", 1, true) then
					return nil, "rename failed"
				end
				return rename(from, to)
			end
			local crypto = require("memo.crypto")
			local encrypt = crypto.encrypt_from_stdin
			crypto.encrypt_from_stdin = function(path, lines, bufnr, opts)
				local success, err = encrypt(path, lines, bufnr, opts)
				vim.api.nvim_buf_set_lines(source_bufnr, 0, -1, false, { "changed during write" })
				return success, err
			end
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = true })
		end, source)
		n.command("write")

		eq({ "changed during write" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq({ "existing", "", "keep me" }, note_lines("destination.md.asc"))

		t.retry(nil, 5000, function()
			ok(n.exec_capture("messages"):find("could not be restored", 1, true) ~= nil)
		end)

		local messages = n.exec_capture("messages")
		ok(messages:find("source changed while writing", 1, true) ~= nil)
	end)

	it("restores an empty destination as a zero-byte file when the source changes", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
		helpers.write_file(destination, "")

		n.exec_lua(function(source_bufnr)
			local crypto = require("memo.crypto")
			local encrypt = crypto.encrypt_from_stdin
			crypto.encrypt_from_stdin = function(path, lines, bufnr, opts)
				local success, err = encrypt(path, lines, bufnr, opts)
				vim.api.nvim_buf_set_lines(source_bufnr, 0, -1, false, { "changed during write" })
				return success, err
			end
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = true })
		end, source)
		n.command("write")

		eq({ "changed during write" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(1, vim.fn.filereadable(destination))
		eq(0, vim.fn.getfsize(destination))
	end)

	it("does not remove the source selection when the destination write fails", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		n.exec_lua(function(...)
			require("memo.crypto").encrypt_from_stdin = function()
				return false, "write failed"
			end
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, remove_from_source = true })
		end)
		n.command("write")

		eq({ "keep me" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		ok(n.api.nvim_buf_is_valid(n.api.nvim_get_current_buf()))
	end)

	it("keeps the source selection when refile content is empty", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		n.exec_lua([[ require("memo.refile").create({ range = 1, line1 = 1, line2 = 1 }) ]])
		n.api.nvim_buf_set_lines(n.api.nvim_get_current_buf(), 0, -1, false, { "" })
		n.command("write")

		eq({ "keep me" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(0, vim.fn.filereadable(vim.env.NOTES_DIR .. "/destination.md.asc"))
	end)

	it("keeps the source selection when the destination prompt is cancelled", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		n.exec_lua(function(...)
			require("memo.utils").prompt_note_path = function()
				return nil
			end
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, prompt_path = true })
		end)
		n.command("write")

		eq({ "keep me" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(0, vim.fn.filereadable(vim.env.NOTES_DIR .. "/destination.md.asc"))
	end)

	it("rejects paths outside the notes directory", function()
		local source = n.api.nvim_get_current_buf()
		n.api.nvim_buf_set_lines(source, 0, -1, false, { "keep me" })

		n.exec_lua(function(...)
			require("memo.utils").prompt_note_path = function()
				return "../outside.md"
			end
			require("memo.refile").create({ range = 1, line1 = 1, line2 = 1, prompt_path = true })
		end)
		n.command("write")

		eq({ "keep me" }, n.api.nvim_buf_get_lines(source, 0, -1, false))
		eq(0, vim.fn.filereadable(vim.env.NOTES_DIR .. "/destination.md.asc"))
	end)
end)
