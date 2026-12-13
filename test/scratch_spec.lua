local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, setup, teardown = t.describe, t.it, t.before_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok

describe("scratch", function()
	before_each(function()
		helpers.restart(n)

		n.exec_lua([[ M = require('memo.scratch') ]])
	end)

	local function cwd_key()
		return require("memo.scratch").encode_cwd_key(vim.fn.getcwd())
	end

	describe("cwd_key", function()
		it("encodes non-word characters as percent escapes", function()
			n.exec_lua("vim.fn.delete('/tmp/memo-cwd key', 'rf')")
			n.exec_lua("vim.fn.mkdir('/tmp/memo-cwd key', 'p')")
			n.exec_lua("vim.fn.chdir('/tmp/memo-cwd key')")

			local expected = vim.fn.resolve("/tmp/memo-cwd key"):gsub("/", "%%2F"):gsub(" ", "%%20")
			eq(expected, n.exec_lua("return M.cwd_key()"))
		end)

		it("maps distinct paths to distinct keys", function()
			local dotted = n.exec_lua([[return  M.encode_cwd_key(...) ]], "/tmp/foo.bar")
			local slashed = n.exec_lua([[return  M.encode_cwd_key(...) ]], "/tmp/foo/bar")

			eq("%2Ftmp%2Ffoo%2Ebar", dotted)
			eq("%2Ftmp%2Ffoo%2Fbar", slashed)
			ok(dotted ~= slashed)
		end)

		it("encodes a literal percent sign reversibly", function()
			local encoded = n.exec_lua([[return  M.encode_cwd_key(...) ]], "/tmp/a%20b")

			eq("%2Ftmp%2Fa%2520b", encoded)
			eq("/tmp/a%20b", n.exec_lua([[return  M.decode_cwd_key(...) ]], encoded))
		end)

		it("round-trips a path through encode and decode", function()
			local path = "/tmp/memo foo/bar.baz"
			local encoded = n.exec_lua([[return  M.encode_cwd_key(...) ]], path)

			eq(path, n.exec_lua([[return  M.decode_cwd_key(...) ]], encoded))
		end)
	end)

	describe("display_scratch / filename_from_display", function()
		local function roundtrip(name)
			return require("memo.scratch").filename_from_display(require("memo.scratch").display_scratch(name))
		end

		it("decodes the cwd key into a readable path", function()
			local name = "%2FUsers%2Fdev%2Fproject-scratch.asc"

			eq("/Users/dev/project-scratch.asc", require("memo.scratch").display_scratch(name))
		end)

		it("round-trips to the real filename", function()
			local names = {
				"%2FUsers%2Fdev%2Fproject-scratch.asc",
				"my-project-scratch.gpg",
				"%2Ftmp%2Fmemo-scratch-scratch.gpg",
				"%2FUsers%2Fdev%2Fproject-scratch.md.asc",
			}

			for _, name in ipairs(names) do
				eq(name, roundtrip(name))
			end
		end)

		it("keeps the content extension in the displayed name", function()
			local name = "%2FUsers%2Fdev%2Fproject-scratch.md.asc"

			eq("/Users/dev/project-scratch.md.asc", require("memo.scratch").display_scratch(name))
		end)

		it("passes through names that are not scratch files", function()
			local name = "important.asc"

			eq(name, require("memo.scratch").display_scratch(name))
			eq(name, require("memo.scratch").filename_from_display(name))
		end)
	end)

	describe("with gpg key without password", function()
		setup(function()
			helpers.setup_test_env()
			helpers.create_gpg_key("mock@example.com")
		end)

		before_each(function()
			n.exec_lua([[ vim.fn.delete(vim.fs.joinpath(vim.fn.stdpath("data"), "memo-scratch"), "rf") ]])
		end)

		teardown(function()
			helpers.cleanup_test_env()
		end)

		it("opens a scratch buffer named as a real file in the nvim data dir", function()
			n.exec_lua("M.open_or_create()")

			local buffer = n.api.nvim_get_current_buf()
			local name = n.api.nvim_buf_get_name(buffer)

			ok(vim.startswith(name, vim.fn.stdpath("data") .. "/memo-scratch/"))
			eq("asc", vim.fn.fnamemodify(name, ":e"))
		end)

		it("uses vim.g.memo_scratch_dir when set", function()
			n.exec_lua(function(...)
				vim.g.memo_scratch_dir = vim.env.HOME .. "/memo-custom-scratch"

				-- Rerun setup to ensurethe custom global is picked up.
				require("memo.config").setup()
			end)
			n.exec_lua("M.open_or_create()")
			local buffer = n.api.nvim_get_current_buf()
			local name = n.api.nvim_buf_get_name(buffer)

			ok(vim.startswith(name, vim.env.HOME .. "/memo-custom-scratch/"))
			eq("asc", vim.fn.fnamemodify(name, ":e"))
		end)

		it("names the scratch file after the cwd", function()
			n.exec_lua("M.open_or_create()")

			local name = n.api.nvim_buf_get_name(0)

			ok(name:find(cwd_key() .. "-scratch.asc", 1, true) ~= nil)
		end)

		it("uses the extension option before the note extension", function()
			n.exec_lua([[ M.open_or_create({ extension = "md" }) ]])

			local name = n.api.nvim_buf_get_name(0)

			ok(name:find(cwd_key() .. "-scratch.md.asc", 1, true) ~= nil)
			eq("markdown", n.exec_lua("return vim.bo.filetype"))
		end)

		it("ignores an empty extension option", function()
			n.exec_lua([[ M.open_or_create({ extension = "" }) ]])

			local name = n.api.nvim_buf_get_name(0)

			ok(name:find(cwd_key() .. "-scratch.asc", 1, true) ~= nil)
		end)

		it("reopens the same extension scratch on repeated calls", function()
			n.exec_lua([[ M.open_or_create({ extension = "md" }) ]])
			local first = n.api.nvim_buf_get_name(0)

			n.exec_lua([[ M.open_or_create({ extension = "md" }) ]])
			local second = n.api.nvim_buf_get_name(0)

			eq(second, first)
		end)

		it("opens in a new tab when the window split is tab", function()
			n.exec_lua("M.open_or_create({ window = { split = 'tab' } })")

			local buffer = n.api.nvim_get_current_buf()
			local name = n.api.nvim_buf_get_name(buffer)

			eq(2, n.fn.tabpagenr("$"))
			ok(vim.startswith(name, vim.fn.stdpath("data") .. "/memo-scratch/"))
		end)

		it("opens beside the current window when the window split is vsplit", function()
			local wins_before = #n.api.nvim_list_wins()

			n.exec_lua("M.open_or_create({ window = { split = 'vsplit' } })")

			eq(wins_before + 1, #n.api.nvim_list_wins())
		end)

		it("does not show the [Not edited] flag", function()
			n.exec_lua("M.open_or_create()")

			local info = n.exec_capture("file")
			ok(info:find("[Not edited]", 1, true) == nil)
		end)

		it("encrypts scratch content to the nvim data dir on write", function()
			n.exec_lua("M.open_or_create()")
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "Secret scratch content", "<Esc>")
			n.command("write")

			eq(1, n.fn.filereadable(name))
			eq("-----BEGIN PGP MESSAGE-----", n.fn.readfile(name)[1])

			local result = helpers.decrypt_file(name)
			eq(0, result.code)
			ok(assert(result.stdout):find("Secret scratch content") ~= nil)
		end)

		it("encrypts and decrypts content in an extension scratch", function()
			n.exec_lua([[ M.open_or_create({ extension = "md" }) ]])
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "# Markdown scratch", "<Esc>")
			n.command("write")

			eq(1, n.fn.filereadable(name))
			eq("-----BEGIN PGP MESSAGE-----", n.fn.readfile(name)[1])

			local result = helpers.decrypt_file(name)
			eq(0, result.code)
			eq("# Markdown scratch", vim.trim(result.stdout or ""))
		end)

		it("encrypts with a passphrase when the passphrase mode is configured", function()
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return "scratch-sym"
				end
			end)
			n.exec_lua("M.open_or_create({ encryption = { mode = 'passphrase' } })")
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "secret scratch", "<Esc>")
			n.command("write")

			eq(1, n.fn.filereadable(name))
			ok(helpers.is_symmetric_file(name))

			-- A later write keeps the passphrase, now read back from the file.
			n.feed("A", " more", "<Esc>")
			n.command("write")

			ok(helpers.is_symmetric_file(name))

			local result = helpers.decrypt_symmetric_file(name, "scratch-sym")
			eq(0, result.code)
			eq("secret scratch more", vim.trim(result.stdout or ""))
		end)

		it("leaves no scratch file behind when the initial passphrase is dismissed", function()
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return ""
				end
			end)

			local created = n.exec_lua([[return  M.open_or_create({ encryption = { mode = "passphrase" } }) ]])
			local name = n.api.nvim_buf_get_name(0)

			ok(not created)
			eq(0, n.fn.filereadable(name))
		end)

		it("takes the mode as a command argument", function()
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return "cmd-sym"
				end
			end)
			n.command("MemoScratch passphrase")

			local name = n.api.nvim_buf_get_name(0)
			n.feed("i", "cmd scratch", "<Esc>")
			n.command("write")

			ok(helpers.is_symmetric_file(name))

			local result = helpers.decrypt_symmetric_file(name, "cmd-sym")
			eq(0, result.code)
			eq("cmd scratch", vim.trim(result.stdout or ""))
		end)

		it("opens the split given after the mode", function()
			n.exec_lua(function(...)
				require("memo.gpg").prompt_passphrase = function()
					return "split-sym"
				end
			end)

			local wins_before = #n.api.nvim_list_wins()

			n.command("MemoScratch passphrase vsplit")

			eq(wins_before + 1, #n.api.nvim_list_wins())
		end)

		it("encrypts to the key when the command is given key mode", function()
			n.command("MemoScratch key")

			local name = n.api.nvim_buf_get_name(0)
			n.feed("i", "keyed scratch", "<Esc>")
			n.command("write")

			eq(1, n.fn.filereadable(name))
			ok(not helpers.is_symmetric_file(name))
		end)

		it("rejects an unknown split argument", function()
			local wins_before = #n.api.nvim_list_wins()

			n.exec_lua([[pcall(vim.cmd, "MemoScratch bogus")]])

			ok(
				n.exec_capture("messages"):find([[MemoScratch: expected split, vsplit or tab, got "bogus"]], 1, true)
					~= nil
			)
			eq(wins_before, #n.api.nvim_list_wins())
		end)

		it("keeps the buffer open after writing", function()
			n.exec_lua("M.open_or_create()")
			local buffer = n.api.nvim_get_current_buf()
			local name = n.api.nvim_buf_get_name(buffer)

			n.feed("i", "content", "<Esc>")
			n.command("write")

			ok(n.api.nvim_buf_is_valid(buffer))
			eq(name, n.api.nvim_buf_get_name(buffer))
		end)

		it("survives switching away", function()
			n.exec_lua("M.open_or_create()")
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "sticky", "<Esc>")
			n.command("write")

			n.command("enew")

			eq(1, n.fn.bufexists(name))

			n.command("buffer " .. vim.fn.fnameescape(name))
			local buffer = n.api.nvim_get_current_buf()
			local lines = n.api.nvim_buf_get_lines(buffer, 0, -1, false)

			eq({ "sticky" }, lines)
		end)

		it("re-encrypts updated content on subsequent writes", function()
			n.exec_lua("M.open_or_create()")
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "First line", "<Esc>")
			n.command("write")

			n.feed("A", "\nSecond line", "<Esc>")
			n.command("write")

			local result = helpers.decrypt_file(name)
			ok(assert(result.stdout):find("First line") ~= nil)
			ok(assert(result.stdout):find("Second line") ~= nil)
		end)

		it("restores scratch buffers from a session", function()
			n.exec_lua("M.open_or_create()")

			n.feed("i", "Session restored content", "<Esc>")
			n.command("write")
			local name = n.api.nvim_buf_get_name(0)

			n.command("mksession! /tmp/memo_session.vim")
			helpers.restart(n)
			n.exec_lua([[ M = require('memo.scratch') ]])

			n.command("source /tmp/memo_session.vim")

			eq(1, n.fn.bufexists(name))

			local buffer = n.fn.bufnr(name)
			t.retry(nil, 5000, function()
				local l = n.api.nvim_buf_get_lines(buffer, 0, -1, false)
				ok(#l > 0 and l[1] ~= "")
			end)

			local lines = n.api.nvim_buf_get_lines(buffer, 0, -1, false)
			eq({ "Session restored content" }, lines)
		end)

		it("reopens the same scratch buffer on repeated calls", function()
			n.exec_lua("M.open_or_create()")
			local first = n.api.nvim_buf_get_name(0)

			n.exec_lua("M.open_or_create()")
			local second = n.api.nvim_buf_get_name(0)

			eq(second, first)
		end)

		it("keeps unsaved content when reopening the scratch buffer", function()
			n.exec_lua("M.open_or_create()")
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "unsaved scratch", "<Esc>")
			n.exec_lua("M.open_or_create()")

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)

			eq(name, n.api.nvim_buf_get_name(0))
			eq({ "unsaved scratch" }, lines)
			ok(n.exec_lua("return vim.bo.modified") == true)
		end)

		it("loads content when opening an existing scratch file directly", function()
			n.exec_lua("M.open_or_create()")
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "durable content", "<Esc>")
			n.command("write")

			n.command("enew")
			n.command("edit " .. vim.fn.fnameescape(name))

			t.retry(nil, 5000, function()
				local l = n.api.nvim_buf_get_lines(0, 0, -1, false)
				ok(#l > 0 and l[1] ~= "")
			end)

			local lines = n.api.nvim_buf_get_lines(0, 0, -1, false)
			eq({ "durable content" }, lines)
		end)

		it("keeps the encrypted file when the buffer is deleted", function()
			n.exec_lua("M.open_or_create()")
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "content", "<Esc>")
			n.command("write")

			n.command("bdelete")

			eq(0, n.fn.buflisted(name))
			eq(1, n.fn.filereadable(name))
		end)

		it("does not delete unrelated note files in scratch dir", function()
			local scratch_dir = vim.fs.joinpath(vim.fn.stdpath("data") --[[@as string]], "memo-scratch")
			local encrypted = vim.fs.joinpath(scratch_dir, "important.gpg")

			vim.fn.mkdir(scratch_dir, "p")
			helpers.encrypt_file(encrypted, "Do not delete")

			n.command("edit " .. encrypted)
			n.command("bdelete!")

			eq(1, n.fn.filereadable(encrypted))
		end)

		it("keeps the encrypted file when the buffer is wiped", function()
			n.exec_lua("M.open_or_create()")
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "content", "<Esc>")
			n.command("write")

			n.command("bwipeout")

			eq(0, n.fn.bufexists(name))
			eq(1, n.fn.filereadable(name))
		end)

		it("saves a scratch buffer as a note in the notes dir", function()
			n.command("MemoScratch")
			local scratch_buf = n.api.nvim_get_current_buf()
			local scratch = n.api.nvim_buf_get_name(scratch_buf)

			n.feed("i", "Scratch to note", "<Esc>")
			n.command("write")

			-- stub the interactive prompt with the note name
			n.exec_lua("vim.fn.input = function() return 'ideas' end")
			n.command("MemoSaveAsNote")

			local note = vim.env.NOTES_DIR .. "/ideas.asc"
			eq(1, n.fn.filereadable(note))
			ok(n.api.nvim_buf_is_valid(scratch_buf))
			eq(1, n.fn.filereadable(scratch))

			local result = helpers.decrypt_file(note)
			eq(0, result.code)
			ok(assert(result.stdout):find("Scratch to note") ~= nil)
		end)

		it("respects the typed name and appends the note extension", function()
			n.command("MemoScratch")
			n.feed("i", "content", "<Esc>")
			n.exec_lua("vim.fn.input = function() return 'ideas.md' end")
			n.command("MemoSaveAsNote")

			eq(1, n.fn.filereadable(vim.env.NOTES_DIR .. "/ideas.md.asc"))
		end)

		it("saves a regular note buffer as a note and keeps it open", function()
			local note = vim.env.NOTES_DIR .. "/scratch-check.md"
			n.command("edit " .. vim.fn.fnameescape(note))

			n.exec_lua("vim.fn.input = function() return 'cloned' end")
			n.command("MemoSaveAsNote")

			eq(1, n.fn.filereadable(vim.env.NOTES_DIR .. "/cloned.asc"))
			local buf = n.api.nvim_get_current_buf()
			ok(n.api.nvim_buf_is_valid(buf))
		end)
	end)

	describe("with gpg key with password", function()
		local gpg_key_password = "test"

		setup(function()
			helpers.setup_test_env()
			helpers.create_gpg_key("mock-password@example.com", gpg_key_password)
		end)

		before_each(function()
			n.exec_lua([[ vim.fn.delete(vim.fs.joinpath(vim.fn.stdpath("data"), "memo-scratch"), "rf") ]])
		end)

		teardown(function()
			helpers.cleanup_test_env()
		end)

		it("encrypts scratch content when gpg key has password", function()
			n.exec_lua("M.open_or_create()")
			local name = n.api.nvim_buf_get_name(0)

			n.feed("i", "Secret scratch content", "<Esc>")
			n.command("write")

			eq(1, n.fn.filereadable(name))

			helpers.cache_gpg_password(gpg_key_password)

			local result = helpers.decrypt_file(name)
			eq(0, result.code)
			ok(assert(result.stdout):find("Secret scratch content") ~= nil)
		end)

		it("saves a scratch buffer as a note when gpg key has password", function()
			n.command("MemoScratch")
			local scratch_buf = n.api.nvim_get_current_buf()

			n.feed("i", "Password note content", "<Esc>")
			helpers.cache_gpg_password(gpg_key_password)

			n.exec_lua("vim.fn.input = function() return 'password-note' end")
			n.command("MemoSaveAsNote")

			local note = vim.env.NOTES_DIR .. "/password-note.asc"
			eq(1, n.fn.filereadable(note))
			ok(n.api.nvim_buf_is_valid(scratch_buf))

			local result = helpers.decrypt_file(note)
			eq(0, result.code)
			ok(assert(result.stdout):find("Password note content") ~= nil)
		end)
	end)
end)
