local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, setup, teardown = t.describe, t.it, t.before_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok

describe("new_note", function()
	local gpg_key_password = "test"

	setup(function()
		helpers.setup_test_env()
		helpers.create_gpg_key("mock-password@example.com", gpg_key_password)
		helpers.cache_gpg_password(gpg_key_password)
	end)

	---The screen size the window defaults are taken from, which is not the size
	---of the current window once earlier tests have left splits open.
	local function screen_size()
		local lines = n.api.nvim_get_option_value("lines", { scope = "global" })
		local columns = n.api.nvim_get_option_value("columns", { scope = "global" })

		return lines, columns
	end

	---Opens a buffer to select from, and returns its path.
	local function open_source()
		local source = vim.env.NOTES_DIR .. "/random.txt"
		n.command("edit " .. vim.fn.fnameescape(source))
		n.api.nvim_buf_set_lines(0, 0, -1, false, {
			"alpha beta gamma",
			"delta epsilon",
		})

		return source
	end

	teardown(function()
		helpers.cleanup_test_env()
	end)

	before_each(function()
		helpers.restart(n)

		n.exec_lua(function(...)
			vim.g.memo_notes_dir = ...
		end, vim.env.NOTES_DIR)
	end)

	describe("create", function()
		it("creates an encrypted note and opens it", function()
			local created = n.exec_lua([[return  require("memo.new_note").create({ path = "inbox.md" }) ]])

			ok(created)
			eq(1, n.fn.filereadable(vim.env.NOTES_DIR .. "/inbox.md.asc"))
			eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/inbox.md"))

			local decrypted = helpers.decrypt_file(vim.env.NOTES_DIR .. "/inbox.md.asc")
			eq(0, decrypted.code)
		end)

		it("recreates a note after its file is deleted repeatedly", function()
			local path = "recreated.md"
			local file = vim.env.NOTES_DIR .. "/" .. path .. ".asc"

			local function create_and_delete()
				ok(n.exec_lua([[return  require("memo.new_note").create({ path = "recreated.md" }) ]]) == true)

				-- Exercise the normal edit/autocmd path and wait for decryption.
				n.command("edit " .. vim.fn.fnameescape(file))
				t.retry(nil, 10000, function()
					ok(not n.exec_lua("return vim.b.decrypting"))
				end)

				local bufnr = n.api.nvim_get_current_buf()

				eq(file, n.api.nvim_buf_get_name(bufnr))
				ok(n.api.nvim_buf_is_loaded(bufnr))
				eq(1, n.fn.filereadable(file))

				-- Delete the file but deliberately leave its buffer loaded.
				eq(0, n.fn.delete(file))
				ok(n.api.nvim_buf_is_valid(bufnr))
				ok(n.api.nvim_buf_is_loaded(bufnr))
				eq(file, n.api.nvim_buf_get_name(bufnr))
			end

			n.exec_lua("vim.v.errmsg = ''")

			create_and_delete()
			create_and_delete()

			ok(n.exec_lua([[return  require("memo.new_note").create({ path = "recreated.md" }) ]]) == true)
			local errmsg = n.exec_lua("return vim.v.errmsg")
			ok(errmsg:find("E211") == nil)
			eq(1, n.fn.filereadable(file))
			eq(file, n.api.nvim_buf_get_name(0))
		end)
		it("sets the filetype from the note name, without the note extension", function()
			n.exec_lua([[return  require("memo.new_note").create({ path = "typed.md" }) ]])

			eq("asc", n.api.nvim_buf_get_name(0):match("%.(%w+)$"))
			eq("markdown", n.exec_lua("return vim.bo.filetype"))
		end)

		it("creates a passphrase note when the symmetric mode is configured", function()
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return "new-sym"
				end
			end)

			local created = n.exec_lua(
				[[return  require("memo.new_note").create({ path = "sym.md", encryption = { mode = "passphrase" } }) ]]
			)

			ok(created)

			local note = vim.env.NOTES_DIR .. "/sym.md.asc"
			eq(1, n.fn.filereadable(note))
			ok(helpers.is_symmetric_file(note))
		end)

		it("takes the mode as a command argument", function()
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return "cmd-sym"
				end
			end)
			n.command([[MemoNewNote passphrase cmd-flag.md]])

			local note = vim.env.NOTES_DIR .. "/cmd-flag.md.asc"
			eq(1, n.fn.filereadable(note))
			ok(helpers.is_symmetric_file(note))
		end)

		it("encrypts to the key when the command is given no mode", function()
			n.command([[MemoNewNote cmd-default.md]])

			local note = vim.env.NOTES_DIR .. "/cmd-default.md.asc"
			eq(1, n.fn.filereadable(note))
			ok(not helpers.is_symmetric_file(note))
		end)

		it("prompts for the passphrase twice when it creates a passphrase note", function()
			n.exec_lua(function(...)
				vim.g.memo_passphrase_prompts = 0
				local gpg = require("memo.gpg")

				gpg.prompt_passphrase = function()
					vim.g.memo_passphrase_prompts = vim.g.memo_passphrase_prompts + 1
					return "new-sym"
				end
			end)

			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "twice.md", encryption = { mode = "passphrase" } }) ]]
			)

			eq(2, n.exec_lua([[return  vim.g.memo_passphrase_prompts ]]))
			ok(helpers.is_symmetric_file(vim.env.NOTES_DIR .. "/twice.md.asc"))
		end)

		it("does not create the note when the confirmation does not match", function()
			n.exec_lua(function(...)
				local answers = { "first answer", "second answer" }
				vim.g.memo_passphrase_prompts = 0
				local gpg = require("memo.gpg")

				gpg.prompt_passphrase = function()
					vim.g.memo_passphrase_prompts = vim.g.memo_passphrase_prompts + 1
					return answers[vim.g.memo_passphrase_prompts]
				end
			end)

			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "mismatch.md", encryption = { mode = "passphrase" } }) ]]
			)

			eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/mismatch.md.asc"))
			ok(n.exec_capture("messages"):find("the passphrases do not match") ~= nil)
		end)

		it("keeps the passphrase note encrypted when the buffer is written again", function()
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return "new-sym"
				end
			end)

			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "sym-again.md", encryption = { mode = "passphrase" } }) ]]
			)
			n.api.nvim_buf_set_lines(0, 0, -1, false, { "changed body" })
			n.command("silent write")

			local note = vim.env.NOTES_DIR .. "/sym-again.md.asc"
			ok(helpers.is_symmetric_file(note))

			local result = helpers.decrypt_symmetric_file(note, "new-sym")
			eq("changed body", vim.trim(result.stdout or ""))
		end)

		it("does not re-encrypt when a new note is written again unchanged", function()
			n.exec_lua([[return  require("memo.new_note").create({ path = "unchanged.md" }) ]])

			n.exec_lua(function(...)
				local crypto = require("memo.crypto")
				local real = crypto.encrypt_from_stdin
				vim.g.memo_test_encrypt_calls = 0
				crypto.encrypt_from_stdin = function(...)
					vim.g.memo_test_encrypt_calls = vim.g.memo_test_encrypt_calls + 1
					return real(...)
				end
			end)

			-- Not `silent`: it keeps `vim.notify` out of `:messages`.
			n.command("write")

			eq("No changes detected", n.exec_capture("messages"))
			eq(0, n.exec_lua("return vim.g.memo_test_encrypt_calls"))
		end)

		it("does not create the note when the passphrase prompt is dismissed", function()
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return ""
				end
			end)

			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "no-sym.md", encryption = { mode = "passphrase" } }) ]]
			)

			eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/no-sym.md.asc"))
			-- A dismissed prompt is a cancellation, not an error to report.
			eq("", n.exec_capture("messages"))
		end)

		it("prompts for the path and uses the default when the prompt is accepted", function()
			n.exec_lua(function(...)
				vim.fn.input = function(_, default)
					return default
				end
			end)

			local created = n.exec_lua([[return  require("memo.new_note").create() ]])
			local default_path = vim.env.NOTES_DIR .. "/" .. os.date("%Y-%m-%d.md") .. ".asc"

			ok(created)
			eq(1, n.fn.filereadable(default_path))
		end)

		it("prompts for the path and uses what is entered", function()
			n.exec_lua(function(...)
				vim.fn.input = function()
					return "prompted.md"
				end
			end)

			local created = n.exec_lua([[return  require("memo.new_note").create() ]])

			ok(created)
			eq(1, n.fn.filereadable(vim.env.NOTES_DIR .. "/prompted.md.asc"))
		end)

		it("aborts when the path prompt is emptied", function()
			n.exec_lua(function(...)
				vim.fn.input = function()
					return ""
				end
			end)

			ok(not n.exec_lua([[return  require("memo.new_note").create() ]]))
			eq("MemoNewNote: empty note path", n.exec_capture("messages"))
		end)

		it("opens the note in a configured split", function()
			local win_before = n.api.nvim_get_current_win()
			local wins_before = #n.api.nvim_list_wins()

			local created = n.exec_lua(function(...)
				return require("memo.new_note").create({
					path = "split.md",
					template = "## Notes ${cursor} (kept)",
					window = { split = "vsplit", size = 0.5, position = "botright" },
				})
			end)

			ok(created)
			eq(wins_before + 1, #n.api.nvim_list_wins())

			local win = n.api.nvim_get_current_win()
			ok(win ~= win_before)
			eq(vim.env.NOTES_DIR .. "/split.md.asc", n.api.nvim_buf_get_name(0))

			-- The template cursor lands in the note's window, not the one the
			-- call was made from.
			eq({ 1, 9 }, n.api.nvim_win_get_cursor(win))
		end)

		it("defaults a partial window config", function()
			local _, columns = screen_size()

			local created = n.exec_lua(function(...)
				return require("memo.new_note").create({ path = "partial.md", window = { split = "vsplit" } })
			end)

			ok(created)

			local win = n.api.nvim_get_current_win()
			-- A vsplit, half the screen wide.
			eq(math.floor(columns / 2), n.api.nvim_win_get_width(win))
		end)

		it("treats a size of 1 or less as a share of the screen", function()
			local lines, columns = screen_size()

			local created = n.exec_lua(
				[[return  require("memo.new_note").create({ path = "ratio.md", window = { size = 0.25 } }) ]]
			)

			ok(created)
			eq(math.floor(lines / 4), n.api.nvim_win_get_height(n.api.nvim_get_current_win()))

			local second = n.exec_lua(
				[[return  require("memo.new_note").create({ path = "ratio-width.md", window = { split = "vsplit", size = 0.25 } }) ]]
			)

			ok(second)
			eq(math.floor(columns / 4), n.api.nvim_win_get_width(n.api.nvim_get_current_win()))
		end)

		it("defaults the size and position of an empty window config", function()
			local lines = screen_size()
			local width_before = n.api.nvim_win_get_width(0)

			local created =
				n.exec_lua([[return  require("memo.new_note").create({ path = "emptywin.md", window = {} }) ]])

			ok(created)

			local win = n.api.nvim_get_current_win()
			-- Half the screen tall, and a horizontal split, so the width is
			-- untouched.
			eq(math.floor(lines / 2), n.api.nvim_win_get_height(win))
			eq(width_before, n.api.nvim_win_get_width(win))
		end)

		it("keeps the current window when no window config is given", function()
			local win_before = n.api.nvim_get_current_win()
			local wins_before = #n.api.nvim_list_wins()

			local created = n.exec_lua([[return  require("memo.new_note").create({ path = "samewin.md" }) ]])

			ok(created)
			eq(wins_before, #n.api.nvim_list_wins())
			eq(win_before, n.api.nvim_get_current_win())
		end)

		it("takes a selection from the source window into the split", function()
			open_source()

			n.api.nvim_win_set_cursor(0, { 1, 6 })
			n.command("normal! v")
			n.api.nvim_win_set_cursor(0, { 1, 9 })

			local created = n.exec_lua(function(...)
				return require("memo.new_note").create({
					path = "split-selection.md",
					template = "## Notes\n- ${cursor}",
					window = { split = "split", size = 0.5, position = "botright" },
				})
			end)

			ok(created)

			local result = helpers.decrypt_file(vim.env.NOTES_DIR .. "/split-selection.md.asc")
			eq(0, result.code)
			eq("## Notes\n- beta\n", result.stdout)
		end)

		it("creates notes in nested directories", function()
			local created =
				n.exec_lua([[return  require("memo.new_note").create({ path = "journals/2026-01-01.md" }) ]])

			ok(created)
			eq(1, n.fn.filereadable(vim.env.NOTES_DIR .. "/journals/2026-01-01.md.asc"))
		end)

		it("fills the note with the template", function()
			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "templated.md", template = "# ${date:%Y}\n\n${cursor}" }) ]]
			)

			eq(0, helpers.decrypt_file(vim.env.NOTES_DIR .. "/templated.md.asc").code)

			n.exec_lua([[ vim.cmd("silent edit " .. vim.env.NOTES_DIR .. "/templated.md.asc") ]])
			t.retry(nil, 10000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			eq({ "# " .. os.date("%Y"), "", "" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
		end)

		it("places the cursor at the template marker", function()
			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "cursor.md", template = "# title\nbody${cursor} here\n" }) ]]
			)

			local cursor = n.api.nvim_win_get_cursor(0)
			eq(2, cursor[1])
			eq(4, cursor[2])
		end)

		it("uses the template passed to the call", function()
			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "configured.md", template = "from call${cursor} here" }) ]]
			)

			local cursor = n.api.nvim_win_get_cursor(0)
			eq(1, cursor[1])
			eq(9, cursor[2])
		end)

		it("prompts before overwriting an existing note and keeps it when declined", function()
			local existing = vim.env.NOTES_DIR .. "/existing.md.gpg"
			helpers.encrypt_file(existing, "old content\n")

			n.exec_lua("vim.fn.confirm = function() return 2 end")

			ok(not n.exec_lua([[return  require("memo.new_note").create({ path = "existing.md.gpg" }) ]]))
			eq("MemoNewNote: aborted", n.exec_capture("messages"))

			eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/existing.md.asc"))

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			ok(assert(decrypted.stdout):find("old content") ~= nil)
		end)

		it("overwrites a note written with the other extension in place", function()
			local existing = vim.env.NOTES_DIR .. "/legacy.md.gpg"
			helpers.encrypt_file(existing, "old content\n")

			n.exec_lua("vim.fn.confirm = function() return 1 end")

			ok(
				n.exec_lua(
					[[return  require("memo.new_note").create({ path = "legacy.md.gpg", template = "fresh${cursor} content" }) ]]
				) == true
			)
			eq(existing, n.api.nvim_buf_get_name(0))
			eq(0, n.fn.filereadable(vim.env.NOTES_DIR .. "/legacy.md.asc"))

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			eq("fresh content\n", decrypted.stdout)
		end)

		it("keeps the .gpg extension when it is configured", function()
			n.exec_lua(function(...)
				require("memo.config").extension = "gpg"
			end)

			local created = n.exec_lua([[return  require("memo.new_note").create({ path = "legacy-default.md" }) ]])

			ok(created)
			eq(1, n.fn.filereadable(vim.env.NOTES_DIR .. "/legacy-default.md.gpg"))
		end)

		it("overwrites an existing note when the user confirms", function()
			local existing = vim.env.NOTES_DIR .. "/existing.md.gpg"
			helpers.encrypt_file(existing, "old content\n")

			n.exec_lua("vim.fn.confirm = function() return 1 end")

			ok(
				n.exec_lua(
					[[return  require("memo.new_note").create({ path = "existing.md.gpg", template = "fresh${cursor} content" }) ]]
				) == true
			)

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			eq("fresh content\n", decrypted.stdout)
		end)

		it("discards the backup once an existing note is overwritten", function()
			local existing = vim.env.NOTES_DIR .. "/overwrite-backup.md.asc"
			helpers.encrypt_file(existing, "old content\n")

			n.exec_lua("vim.fn.confirm = function() return 1 end")

			ok(
				n.exec_lua(
					[[return  require("memo.new_note").create({ path = "overwrite-backup.md.asc", template = "fresh${cursor} content" }) ]]
				) == true
			)

			local stem = existing:gsub("%.asc$", "")
			eq({}, vim.fn.glob(stem .. ".memo-backup-*", false, true))

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			eq("fresh content\n", decrypted.stdout)
		end)

		it("keeps an existing note when a confirmed overwrite selects nothing", function()
			local existing = vim.env.NOTES_DIR .. "/existing-selection.md.asc"
			helpers.encrypt_file(existing, "old content\n")
			local before = vim.fn.readfile(existing, "b")

			open_source()
			n.api.nvim_win_set_cursor(0, { 1, 5 })
			n.command("normal! v")
			n.api.nvim_win_set_cursor(0, { 1, 5 })

			n.exec_lua("vim.fn.confirm = function() return 1 end")

			ok(not n.exec_lua([[return  require("memo.new_note").create({ path = "existing-selection.md.asc" }) ]]))
			eq("MemoNewNote: aborted, selection is empty", n.exec_capture("messages"))

			-- The note is untouched, still decryptable to its old content.
			eq(before, vim.fn.readfile(existing, "b"))

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			ok(assert(decrypted.stdout):find("old content") ~= nil)
		end)

		it("keeps an existing note when a confirmed overwrite passphrase is dismissed", function()
			local existing = vim.env.NOTES_DIR .. "/existing-dismissed.md.asc"
			helpers.encrypt_file(existing, "old content\n")
			local before = vim.fn.readfile(existing, "b")

			n.exec_lua("vim.fn.confirm = function() return 1 end")
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return ""
				end
			end)

			ok(
				not n.exec_lua(
					[[return  require("memo.new_note").create({ path = "existing-dismissed.md.asc", encryption = { mode = "passphrase" } }) ]]
				)
			)

			-- The replacement buffer is dropped, but the note on disk is the old one.
			eq("", n.api.nvim_buf_get_name(0))
			eq(before, vim.fn.readfile(existing, "b"))

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			ok(assert(decrypted.stdout):find("old content") ~= nil)
		end)

		it("keeps an existing note when a confirmed overwrite fails to encrypt", function()
			local existing = vim.env.NOTES_DIR .. "/existing-failed.md.asc"
			helpers.encrypt_file(existing, "old content\n")
			local before = vim.fn.readfile(existing, "b")

			n.exec_lua("vim.fn.confirm = function() return 1 end")
			n.exec_lua(function(...)
				require("memo.crypto").encrypt_from_stdin = function()
					return nil, "encryption failed"
				end
			end)

			ok(not n.exec_lua([[return  require("memo.new_note").create({ path = "existing-failed.md.asc" }) ]]))

			-- The failed replacement buffer is dropped, the original stays on disk.
			eq("", n.api.nvim_buf_get_name(0))
			eq(before, vim.fn.readfile(existing, "b"))
			ok(n.exec_capture("messages"):find("encryption failed") ~= nil)

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			ok(assert(decrypted.stdout):find("old content") ~= nil)
		end)

		it("refuses a path outside the notes dir", function()
			ok(not n.exec_lua([[return  require("memo.new_note").create({ path = "../escape.md" }) ]]))
		end)

		it("encrypts an overwrite when the existing buffer hash matches the template", function()
			local existing = vim.env.NOTES_DIR .. "/same-content.md.asc"
			helpers.encrypt_file(existing, "same content\n")

			-- Load the note so its decrypted content and hash are in the buffer.
			n.command("edit " .. vim.fn.fnameescape(existing))
			t.retry(nil, 10000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			n.exec_lua("vim.fn.confirm = function() return 1 end")

			local created = n.exec_lua(function(...)
				return require("memo.new_note").create({
					path = "same-content.md.asc",
					template = "same content${cursor}",
				})
			end)

			ok(created)
			eq(1, n.fn.filereadable(existing))

			local decrypted = helpers.decrypt_file(existing)
			eq(0, decrypted.code)
			eq("same content\n", decrypted.stdout)
		end)

		it("prompts for a new passphrase when overwriting a symmetric note", function()
			local existing = vim.env.NOTES_DIR .. "/existing-symmetric.md.asc"
			helpers.encrypt_symmetric_file(existing, "old content\n", "old-pass")

			-- Open the note so its old passphrase is cached in the buffer.
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return "old-pass"
				end
			end)
			n.command("edit " .. vim.fn.fnameescape(existing))
			t.retry(nil, 10000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			-- The replacement must prompt twice for its new passphrase.
			n.exec_lua(function(...)
				vim.g.memo_passphrase_prompts = 0
				local gpg = require("memo.gpg")

				gpg.prompt_passphrase = function()
					vim.g.memo_passphrase_prompts = vim.g.memo_passphrase_prompts + 1
					return "new-pass"
				end

				vim.fn.confirm = function()
					return 1
				end
			end)

			local created = n.exec_lua(function(...)
				return require("memo.new_note").create({
					path = "existing-symmetric.md.asc",
					template = "fresh content${cursor}",
					encryption = { mode = "passphrase" },
				})
			end)

			ok(created)
			eq(2, n.exec_lua("return vim.g.memo_passphrase_prompts"))

			local decrypted = helpers.decrypt_symmetric_file(existing, "new-pass")
			eq(0, decrypted.code)
			eq("fresh content\n", decrypted.stdout)
		end)
	end)

	describe("range selection", function()
		it("seeds the note with whole lines from a characterwise visual range via the user command", function()
			open_source()

			n.api.nvim_win_set_cursor(0, { 1, 6 })
			n.command("normal! v")
			n.api.nvim_win_set_cursor(0, { 1, 9 })

			n.exec_lua("vim.fn.input = function() return 'visual' end")
			n.feed(":", "MemoNewNote", "<CR>")

			local note = vim.env.NOTES_DIR .. "/visual.asc"
			eq(1, n.fn.filereadable(note))

			local result = helpers.decrypt_file(note)
			eq(0, result.code)
			eq("alpha beta gamma\n", result.stdout)
		end)

		it("seeds the note with a linewise range via the user command", function()
			open_source()

			n.command("2,2normal! V")
			n.exec_lua("vim.fn.input = function() return 'linewise' end")
			n.feed(":", "MemoNewNote", "<CR>")

			local note = vim.env.NOTES_DIR .. "/linewise.asc"
			t.retry(nil, 5000, function()
				ok(n.fn.filereadable(note) == 1)
			end)
			local result = helpers.decrypt_file(note)
			eq(0, result.code)
			eq("delta epsilon\n", result.stdout)
		end)

		it("inserts a range selection at the template cursor position", function()
			open_source()

			n.exec_lua("vim.fn.input = function() return 'ranged' end")

			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "ranged.md", range = 2, line1 = 2, line2 = 2, template = "## Notes\n- ${cursor} (kept)" }) ]]
			)

			local result = helpers.decrypt_file(vim.env.NOTES_DIR .. "/ranged.md.asc")
			eq(0, result.code)
			eq("## Notes\n- delta epsilon (kept)\n", result.stdout)

			local cursor = n.api.nvim_win_get_cursor(0)
			eq(2, cursor[1])
			eq(15, cursor[2])
		end)

		it("uses the selection as the whole note when the template has no marker", function()
			open_source()

			n.exec_lua("vim.fn.input = function() return 'unmarked' end")

			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "unmarked.md", range = 2, line1 = 2, line2 = 2, template = "## Notes" }) ]]
			)

			local result = helpers.decrypt_file(vim.env.NOTES_DIR .. "/unmarked.md.asc")
			eq(0, result.code)
			eq("delta epsilon\n", result.stdout)
		end)

		it("inserts a visual selection at the template cursor position", function()
			open_source()

			n.api.nvim_win_set_cursor(0, { 1, 6 })
			n.command("normal! v")
			n.api.nvim_win_set_cursor(0, { 1, 9 })
			n.exec_lua(
				[[return  require("memo").new_note({ path = "fromvisual.md", template = "## Notes\n- ${cursor} (kept)" }) ]]
			)

			local result = helpers.decrypt_file(vim.env.NOTES_DIR .. "/fromvisual.md.asc")
			eq(0, result.code)
			eq("## Notes\n- beta (kept)\n", result.stdout)
		end)

		it("inserts a selection into an explicit template", function()
			open_source()

			n.exec_lua("vim.fn.input = function() return 'explicit' end")

			n.exec_lua(
				[[return  require("memo.new_note").create({ path = "explicit.md", range = 2, line1 = 2, line2 = 2, template = "call ${cursor} arg" }) ]]
			)

			local result = helpers.decrypt_file(vim.env.NOTES_DIR .. "/explicit.md.asc")
			eq(0, result.code)
			eq("call delta epsilon arg\n", result.stdout)
		end)

		it("places the cursor at the end of the selection", function()
			open_source()

			n.command("2,2normal! V")
			n.exec_lua("vim.fn.input = function() return 'cursor' end")
			n.feed(":", "MemoNewNote", "<CR>")

			local cursor = n.api.nvim_win_get_cursor(0)
			eq(1, cursor[1])
			eq(0, cursor[2])
		end)
	end)

	describe("nested note autocmds", function()
		it("decrypts a nested note when opened", function()
			vim.fn.mkdir(vim.env.NOTES_DIR .. "/journals", "p")
			helpers.encrypt_file(vim.env.NOTES_DIR .. "/journals/nested.md.gpg", "nested body\n")

			n.exec_lua([[ vim.cmd("silent edit " .. vim.env.NOTES_DIR .. "/journals/nested.md.gpg") ]])
			t.retry(nil, 10000, function()
				ok(not n.exec_lua("return vim.b.decrypting"))
			end)

			eq({ "nested body" }, n.api.nvim_buf_get_lines(0, 0, -1, false))
		end)
	end)
end)
