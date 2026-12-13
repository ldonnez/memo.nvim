local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, after_each = t.describe, t.it, t.before_each, t.after_each
local eq = t.eq
local ok = t.ok

describe("utils", function()
	local util = require("memo.utils")

	describe("get_extension", function()
		it("returns asc", function()
			eq("asc", util.get_extension("test.md.asc"))
		end)

		it("returns gpg", function()
			eq("gpg", util.get_extension("test.md.gpg"))
		end)

		it("returns nil for another extension", function()
			eq(nil, util.get_extension("test.md"))
		end)

		it("returns nil for no extension", function()
			eq(nil, util.get_extension("test"))
		end)
	end)

	describe("strip_extension", function()
		it("strips .asc", function()
			eq("test.md", util.strip_extension("test.md.asc"))
		end)

		it("strips .gpg", function()
			eq("test.md", util.strip_extension("test.md.gpg"))
		end)

		it("keeps another extension", function()
			eq("test.md", util.strip_extension("test.md"))
		end)
	end)

	describe("get_filetype", function()
		it("detects markdown from the name without .asc", function()
			eq("markdown", util.get_filetype("note.md.asc"))
		end)

		it("detects markdown from the name without .gpg", function()
			eq("markdown", util.get_filetype("note.md.gpg"))
		end)

		it("detects lua from the name without the note extension", function()
			eq("lua", util.get_filetype("config.lua.asc"))
		end)

		it("detects text from the name without the note extension", function()
			eq("text", util.get_filetype("note.txt.gpg"))
		end)

		it("returns nil when only the note extension is left", function()
			eq(nil, util.get_filetype("note.asc"))
		end)

		it("returns nil for a name without an extension", function()
			eq(nil, util.get_filetype("note"))
		end)
	end)

	describe("is_in_dir", function()
		it("returns true when path is inside dir", function()
			ok(util.is_in_dir("/tmp/memo_test/sub/note.gpg", "/tmp/memo_test"))
		end)

		it("returns true when dir ends with a slash", function()
			ok(util.is_in_dir("/tmp/memo_test/note.gpg", "/tmp/memo_test/"))
		end)

		it("returns false when path is the dir itself", function()
			ok(not util.is_in_dir("/tmp/memo_test", "/tmp/memo_test"))
		end)

		it("returns false when path is outside dir", function()
			ok(not util.is_in_dir("/tmp/memo_test_other/note.gpg", "/tmp/memo_test"))
		end)

		it("returns false when path escapes dir via ..", function()
			ok(not util.is_in_dir("/tmp/memo_test/../outside/note.gpg", "/tmp/memo_test"))
		end)

		it("returns false for a sibling sharing the dir prefix", function()
			ok(not util.is_in_dir("/tmp/memo_test_evil/note.gpg", "/tmp/memo_test"))
		end)

		it("returns true when dir is the filesystem root", function()
			ok(util.is_in_dir("/tmp/memo_test/note.gpg", "/"))
		end)
	end)

	describe("file_exists", function()
		it("returns true for an existing file", function()
			local path = vim.fn.tempname()
			helpers.write_file(path, "content")

			ok(util.file_exists(path))

			vim.fn.delete(path)
		end)

		it("returns false for a missing file", function()
			ok(not util.file_exists(vim.fn.tempname() .. "/nope.md.gpg"))
		end)

		it("returns false for a directory", function()
			local dir = vim.fn.tempname()
			vim.fn.mkdir(dir, "p")

			ok(not util.file_exists(dir))

			vim.fn.delete(dir, "rf")
		end)
	end)

	describe("file_has_content", function()
		it("returns true for a file with content", function()
			local path = vim.fn.tempname()
			helpers.write_file(path, "content")

			ok(util.file_has_content(path))

			vim.fn.delete(path)
		end)

		it("returns false for an empty file", function()
			local path = vim.fn.tempname()
			helpers.write_file(path, "")

			ok(not util.file_has_content(path))

			vim.fn.delete(path)
		end)

		it("returns false for a missing file", function()
			ok(not util.file_has_content(vim.fn.tempname()))
		end)

		it("returns false for a directory", function()
			local dir = vim.fn.tempname()
			vim.fn.mkdir(dir, "p")

			ok(not util.file_has_content(dir))

			vim.fn.delete(dir, "rf")
		end)
	end)

	describe("is_armored_gpg", function()
		it("returns true for an armored PGP message", function()
			local path = vim.fn.tempname()
			helpers.write_file(path, "-----BEGIN PGP MESSAGE-----\n\nciphertext\n")

			ok(util.is_armored_gpg(path))

			vim.fn.delete(path)
		end)

		it("returns false for a plaintext file", function()
			local path = vim.fn.tempname()
			helpers.write_file(path, "just a plain note\n")

			ok(not util.is_armored_gpg(path))

			vim.fn.delete(path)
		end)

		it("returns false for an empty file", function()
			local path = vim.fn.tempname()
			helpers.write_file(path, "")

			ok(not util.is_armored_gpg(path))

			vim.fn.delete(path)
		end)

		it("returns false for a missing file", function()
			ok(not util.is_armored_gpg(vim.fn.tempname() .. "/nope.md.gpg"))
		end)

		it("returns false for a directory", function()
			local dir = vim.fn.tempname()
			vim.fn.mkdir(dir, "p")

			ok(not util.is_armored_gpg(dir))

			vim.fn.delete(dir, "rf")
		end)
	end)

	describe("build_note_path", function()
		local notes_dir = "/tmp/memo_test_notes"
		local original_notes_dir

		before_each(function()
			original_notes_dir = vim.g.memo_notes_dir
			vim.g.memo_notes_dir = notes_dir
			require("memo.config").setup()
		end)

		after_each(function()
			vim.g.memo_notes_dir = original_notes_dir
			require("memo.config").setup()
		end)

		it("builds a full path inside the notes dir", function()
			eq(notes_dir .. "/note.md.asc", util.build_note_path("note.md"))
		end)

		it("keeps a name that already ends with .asc", function()
			eq(notes_dir .. "/note.md.asc", util.build_note_path("note.md.asc"))
		end)

		it("keeps a name that already ends with .gpg", function()
			eq(notes_dir .. "/note.md.gpg", util.build_note_path("note.md.gpg"))
		end)

		it("builds a full path for a nested name", function()
			eq(notes_dir .. "/journals/2026-01-01.md.asc", util.build_note_path("journals/2026-01-01.md"))
		end)

		it("blocks path traversal with ..", function()
			eq("", util.build_note_path("../escape.md"))
		end)

		it("blocks absolute paths", function()
			eq("", util.build_note_path("/etc/passwd"))
		end)

		it("blocks path traversal with nested ..", function()
			eq("", util.build_note_path("subdir/../../escape.md"))
		end)

		it("returns empty string for empty name", function()
			eq("", util.build_note_path(""))
		end)
	end)

	describe("resolve_note_file", function()
		it("returns empty string for empty path", function()
			eq("", util.resolve_note_file(""))
		end)

		it("returns empty string for directory path (ends with /)", function()
			eq("", util.resolve_note_file("notes/"))
			eq("", util.resolve_note_file("/home/user/notes/"))
		end)

		it("returns path with extension when supported extension provided", function()
			eq("note.md.asc", util.resolve_note_file("note.md.asc"))
			eq("note.md.gpg", util.resolve_note_file("note.md.gpg"))
		end)

		it("appends default extension when no extension provided", function()
			eq("note.md.asc", util.resolve_note_file("note.md"))
		end)
	end)

	describe("resolve_note_file with a custom extension", function()
		local original_extension

		before_each(function()
			original_extension = vim.g.memo_extension
			vim.g.memo_extension = "pgp"
			require("memo.config").setup()
		end)

		after_each(function()
			vim.g.memo_extension = original_extension
			require("memo.config").setup()
		end)

		it("appends the configured extension exactly once", function()
			local once = util.resolve_note_file("note.md")

			eq("note.md.pgp", once)
			eq(once, util.resolve_note_file(once))
			eq("pgp", util.get_extension(once))
		end)
	end)

	describe("resolve_note_path", function()
		local notes_dir = "/tmp/memo_test_notes"
		local original_notes_dir

		before_each(function()
			helpers.setup_test_env()
			original_notes_dir = vim.g.memo_notes_dir
			vim.g.memo_notes_dir = notes_dir
			require("memo.config").setup()
		end)

		after_each(function()
			helpers.cleanup_test_env()
			require("memo.config").setup()
		end)

		it("resolves a relative path against the notes dir", function()
			eq(notes_dir .. "/note.md.asc", util.resolve_note_path("note.md"))
		end)

		it("keeps a relative path that already ends with .asc", function()
			eq(notes_dir .. "/note.md.asc", util.resolve_note_path("note.md.asc"))
		end)

		it("keeps a relative path that already ends with .gpg", function()
			eq(notes_dir .. "/note.md.gpg", util.resolve_note_path("note.md.gpg"))
		end)

		it("resolves a nested relative path", function()
			eq(notes_dir .. "/journals/2026-01-01.md.asc", util.resolve_note_path("journals/2026-01-01.md"))
		end)

		it("keeps an absolute path inside the notes dir", function()
			eq(notes_dir .. "/abs.md.asc", util.resolve_note_path(notes_dir .. "/abs.md"))
		end)

		it("expands a leading tilde", function()
			local home_notes = vim.fn.expand("~") .. "/memo_test_notes"
			vim.g.memo_notes_dir = home_notes
			require("memo.config").setup()

			eq(home_notes .. "/t.md.asc", util.resolve_note_path("~/memo_test_notes/t.md"))
		end)

		it("returns nil for a relative path escaping the notes dir", function()
			eq(nil, util.resolve_note_path("../escape.md"))
		end)

		it("returns nil for an absolute path outside the notes dir", function()
			eq(nil, util.resolve_note_path("/tmp/elsewhere/note.md"))
		end)

		it("returns nil for a sibling directory sharing the notes dir prefix", function()
			eq(nil, util.resolve_note_path(notes_dir .. "_evil/note.md"))
		end)

		it("returns nil for the notes dir itself", function()
			eq(nil, util.resolve_note_path(notes_dir))
		end)

		it("returns nil for an empty path", function()
			eq(nil, util.resolve_note_path(""))
		end)

		it("uses the default extension when none is provided", function()
			eq(notes_dir .. "/note.md.asc", util.resolve_note_path("note.md"))
		end)

		it("keeps the extension that was provided", function()
			helpers.write_file(notes_dir .. "/note.md.gpg", "secret")
			-- The given extension wins, even when only the other one is on disk.
			eq(notes_dir .. "/note.md.asc", util.resolve_note_path("note.md.asc"))
		end)

		it("drops a trailing slash from the notes dir", function()
			vim.g.memo_notes_dir = notes_dir .. "/"
			require("memo.config").setup()

			eq(notes_dir .. "/note.md.asc", util.resolve_note_path("note.md"))
		end)

		it("accepts a note reached through a symlinked notes dir", function()
			local real = "/tmp/memo_test_notes_real_" .. tostring(vim.uv.hrtime())
			local link = real .. "_link"
			vim.fn.mkdir(real, "p")
			vim.uv.fs_symlink(real, link)

			vim.g.memo_notes_dir = link
			require("memo.config").setup()

			eq(link .. "/note.md.asc", util.resolve_note_path("note.md"))

			vim.fn.delete(link)
			vim.fn.delete(real, "rf")
		end)
	end)

	describe("prepare_note_path", function()
		local notes_dir = ""
		local original_notes_dir

		before_each(function()
			notes_dir = vim.fn.tempname()
			vim.fn.mkdir(notes_dir, "p")
			original_notes_dir = vim.g.memo_notes_dir
			vim.g.memo_notes_dir = notes_dir
			require("memo.config").setup()
		end)

		after_each(function()
			vim.g.memo_notes_dir = original_notes_dir
			require("memo.config").setup()
			vim.fn.delete(notes_dir, "rf")
		end)

		it("creates parent directories without prompting for a new note", function()
			local prompted = false
			local original_confirm = vim.fn.confirm
			vim.fn.confirm = function()
				prompted = true
				return 1
			end

			local note_path = util.prepare_note_path("nested/note.md", "MemoTest")
			vim.fn.confirm = original_confirm

			eq(notes_dir .. "/nested/note.md.asc", note_path)
			eq(1, vim.fn.isdirectory(notes_dir .. "/nested"))
			ok(not prompted)
		end)

		it("returns nil when the overwrite prompt is declined", function()
			local note_path = notes_dir .. "/note.md.asc"
			helpers.write_file(note_path, "secret")

			local original_confirm = vim.fn.confirm
			vim.fn.confirm = function()
				return 2
			end

			local prepared = util.prepare_note_path("note.md", "MemoTest")
			vim.fn.confirm = original_confirm

			eq(nil, prepared)
			eq({ "secret" }, vim.fn.readfile(note_path))
		end)

		it("returns the path when the overwrite prompt is accepted", function()
			local note_path = notes_dir .. "/note.md.asc"
			helpers.write_file(note_path, "secret")

			local original_confirm = vim.fn.confirm
			vim.fn.confirm = function()
				return 1
			end

			local prepared = util.prepare_note_path("note.md", "MemoTest")
			vim.fn.confirm = original_confirm

			eq(note_path, prepared)
			eq({ "secret" }, vim.fn.readfile(note_path))
		end)

		it("returns nil for a path outside the notes dir", function()
			local message = require("memo.message")
			local original_defer_error = message.defer_error
			local reported = ""
			message.defer_error = function(fmt, ...)
				reported = string.format(fmt, ...)
			end

			local prepared = util.prepare_note_path("../outside.md", "MemoTest")
			message.defer_error = original_defer_error

			eq(nil, prepared)
			ok(reported:find("note path must be inside the notes directory", 1, true) ~= nil)
			eq(0, vim.fn.filereadable(notes_dir .. "/../outside.md.asc"))
		end)
	end)

	describe("prompt_note_path", function()
		it("returns the entered path", function()
			local original_input = vim.fn.input
			vim.fn.input = function()
				return "typed.md"
			end

			eq("typed.md", util.prompt_note_path("/tmp/notes/default.md.asc", "MemoTest"))

			vim.fn.input = original_input
		end)

		it("returns the default when input returns it unchanged", function()
			local original_input = vim.fn.input
			vim.fn.input = function(_, default)
				return default
			end

			eq("/tmp/notes/default.md.asc", util.prompt_note_path("/tmp/notes/default.md.asc", "MemoTest"))

			vim.fn.input = original_input
		end)

		it("returns nil for an empty path", function()
			local original_input = vim.fn.input
			vim.fn.input = function()
				return ""
			end

			eq(nil, util.prompt_note_path("/tmp/notes/default.md.asc", "MemoTest"))

			vim.fn.input = original_input
		end)
	end)

	describe("confirm", function()
		local original_confirm

		before_each(function()
			original_confirm = vim.fn.confirm
		end)

		after_each(function()
			vim.fn.confirm = original_confirm
		end)

		it("returns true when the user confirms", function()
			vim.fn.confirm = function()
				return 1
			end

			ok(util.confirm("Overwrite?", "MemoTest"))
		end)

		it("returns false and warns when the user declines", function()
			vim.fn.confirm = function()
				return 2
			end

			ok(not util.confirm("Overwrite?", "MemoTest"))

			local messages = vim.api.nvim_exec2("messages", { output = true }).output
			ok(messages:find("MemoTest: aborted", 1, true) ~= nil)
		end)
	end)

	describe("ensure_directories", function()
		it("returns true when the directory already exists", function()
			local dir = vim.fn.tempname() .. "_exists"
			vim.fn.mkdir(dir, "p")

			ok(util.ensure_directories(dir))

			vim.fn.delete(dir, "rf")
		end)

		it("creates nested directories and returns true", function()
			local dir = vim.fn.tempname() .. "/a/b/c"

			ok(util.ensure_directories(dir))
			eq(1, vim.fn.isdirectory(dir))

			vim.fn.delete(dir, "rf")
		end)

		it("returns false when the directory cannot be created", function()
			local blocked = vim.fn.tempname() .. "-blocked-" .. vim.uv.hrtime()
			local dir = blocked .. "/sub"
			helpers.write_file(blocked, "not a directory")

			local message = require("memo.message")
			local original_defer_error = message.defer_error
			local reported = ""
			message.defer_error = function(fmt, ...)
				reported = string.format(fmt, ...)
			end

			local created = util.ensure_directories(dir)
			message.defer_error = original_defer_error

			ok(not created)
			ok(reported:find("Error creating directory", 1, true) ~= nil)
			ok(reported:find(dir, 1, true) ~= nil)

			vim.fn.delete(blocked)
		end)
	end)

	describe("load_plugin", function()
		before_each(function()
			helpers.restart(n)
			n.exec_lua([[M = require("memo.utils")]])
		end)

		it("returns module when already loaded", function()
			local result = util.load_plugin("memo.utils", "memo.nvim")

			eq("table", type(result))
		end)

		it("returns module when only import_name is passed", function()
			local result = util.load_plugin("memo.utils")

			eq("table", type(result))
		end)

		it("returns nil for a missing module instead of the error string", function()
			local result = util.load_plugin("memo.definitely.missing")

			eq(nil, result)
		end)

		it("returns nil for a missing module after the packadd fallback", function()
			local result = n.exec_lua([[return  M.load_plugin("memo.definitely.missing") == nil ]])

			ok(result)
		end)

		it("returns the module when the packadd retry succeeds", function()
			n.exec_lua(function(...)
				vim.cmd = setmetatable({}, {
					__index = function()
						return function() end
					end,
				})
				vim.cmd.packadd = function()
					package.loaded["memo.fake.plugin"] = { files = "here" }
				end
			end)

			local result = n.exec_lua([[return  M.load_plugin("memo.fake.plugin") ]])

			eq("table", type(result))
		end)
	end)

	describe("file_signature", function()
		it("returns a signature for an existing file", function()
			local path = vim.fn.tempname()
			helpers.write_file(path, "content")

			eq("string", type(util.file_signature(path)))

			vim.fn.delete(path)
		end)

		it("returns nil for a missing file", function()
			eq(nil, util.file_signature(vim.fn.tempname()))
		end)

		it("returns the same signature when the file has not changed", function()
			local path = vim.fn.tempname()
			helpers.write_file(path, "content")

			local first = util.file_signature(path)
			local second = util.file_signature(path)

			eq(first, second)

			vim.fn.delete(path)
		end)

		it("returns a different signature when the file size changes", function()
			local path = vim.fn.tempname()
			helpers.write_file(path, "content")

			local before = util.file_signature(path)

			helpers.write_file(path, "updated content with a different size")

			local after = util.file_signature(path)

			t.neq(after, before)

			vim.fn.delete(path)
		end)
	end)
end)
