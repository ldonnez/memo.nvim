local helpers = require("test.helpers")
local t = require("test.testutil")
local describe, it, before_each, after_each = t.describe, t.it, t.before_each, t.after_each
local eq = t.eq
local ok = t.ok

describe("note_backup", function()
	local NoteBackup = require("memo.note_backup")
	local dir = ""

	local function invoke(backup, method)
		return (rawget(backup, method) or rawget(getmetatable(backup), method))(backup)
	end

	local function save(backup)
		return invoke(backup, "save")
	end

	local function restore(backup)
		return invoke(backup, "restore")
	end

	local function discard(backup)
		return invoke(backup, "discard")
	end

	before_each(function()
		dir = vim.fn.tempname()
		vim.fn.mkdir(dir, "p")
	end)

	after_each(function()
		vim.fn.delete(dir, "rf")
	end)

	local function path(name)
		return dir .. "/" .. name
	end

	--- @param file string
	--- @return string[]
	local function read(file)
		return vim.fn.readfile(file)
	end

	describe("save", function()
		it("keeps a copy of the note next to it", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			local saved = save(backup)
			local kept = rawget(backup, "backup_path") --[[@as string]]

			ok(saved)
			eq(1, vim.fn.filereadable(kept))
			eq(read(note), read(kept))
			eq(dir, vim.fn.fnamemodify(kept, ":h"))
		end)

		it("keeps the note extension on the copy", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			save(backup)
			local kept = rawget(backup, "backup_path") --[[@as string]]

			eq(".asc", kept:sub(-4))
		end)

		it("keeps the other note extension on the copy", function()
			local note = path("note.md.gpg")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			save(backup)
			local kept = rawget(backup, "backup_path") --[[@as string]]

			eq(".gpg", kept:sub(-4))
		end)

		it("backs up an empty note", function()
			local note = path("empty.md.asc")
			helpers.write_file(note, "")

			local backup = NoteBackup.new(note)
			save(backup)
			local kept = rawget(backup, "backup_path") --[[@as string]]

			eq(1, vim.fn.filereadable(kept))
		end)

		it("has nothing to keep for a missing note", function()
			local backup = NoteBackup.new(path("missing.md.asc"))

			ok(save(backup))
			eq(nil, rawget(backup, "backup_path"))
		end)

		it("gives each backup its own path", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local first = NoteBackup.new(note)
			local second = NoteBackup.new(note)
			save(first)
			save(second)

			ok(rawget(first, "backup_path") ~= rawget(second, "backup_path"))
		end)

		it("does not overwrite or remove an existing backup path", function()
			local note = path("note.md.asc")
			local target = path("note.md.memo-backup-123.asc")
			helpers.write_file(note, "original body\n")
			helpers.write_file(target, "keep me\n")

			local hrtime = vim.uv.hrtime
			vim.uv.hrtime = function()
				return 123
			end

			local backup = NoteBackup.new(note)
			local success, saved = pcall(function()
				return save(backup)
			end)

			vim.uv.hrtime = hrtime

			ok(success)
			ok(not saved)
			eq({ "keep me" }, read(target))
			eq(nil, rawget(backup, "backup_path"))
		end)
	end)

	describe("restore", function()
		it("puts the original back over a changed note", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			save(backup)

			helpers.write_file(note, "replacement body\n")
			local restored = restore(backup)

			ok(restored)
			eq({ "original body" }, read(note))
			eq(nil, rawget(backup, "backup_path"))
		end)

		it("puts the original back when the replacement removed the note", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			save(backup)
			vim.fn.delete(note)

			ok(restore(backup))
			eq(1, vim.fn.filereadable(note))
			eq({ "original body" }, read(note))
		end)

		it("does nothing without a saved note", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "current body\n")

			local backup = NoteBackup.new(note)

			ok(not restore(backup))
			eq({ "current body" }, read(note))
		end)

		it("can be safely called multiple times (idempotent)", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			save(backup)
			helpers.write_file(note, "replacement body\n")

			-- First restore succeeds
			ok(restore(backup))

			-- Second restore returns false safely without crashing or throwing
			ok(not restore(backup))
			eq({ "original body" }, read(note))
		end)
	end)

	describe("discard", function()
		it("drops the copy and keeps the replacement", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			save(backup)
			local kept = rawget(backup, "backup_path") --[[@as string]]

			helpers.write_file(note, "replacement body\n")
			discard(backup)

			eq(0, vim.fn.filereadable(kept))
			eq({ "replacement body" }, read(note))
			eq(nil, rawget(backup, "backup_path"))
		end)

		it("does nothing without a saved note", function()
			local backup = NoteBackup.new(path("note.md.asc"))

			discard(backup)

			eq(nil, rawget(backup, "backup_path"))
		end)

		it("can be safely called multiple times (idempotent)", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			save(backup)

			-- First discard succeeds
			ok(discard(backup))

			-- Second discard returns true safely (since backup_path is already nil)
			ok(discard(backup))
		end)
	end)

	describe("protect", function()
		it("keeps the note in place while the action runs", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			local kept ---@type string
			local present ---@type boolean

			local success, err = backup:protect(function()
				kept = rawget(backup, "backup_path") --[[@as string]]
				present = vim.fn.filereadable(note) == 1
				helpers.write_file(note, "replacement body\n")
				return true
			end)

			ok(success)
			eq(nil, err)
			ok(present)
			eq(0, vim.fn.filereadable(kept))
			eq({ "replacement body" }, read(note))
			eq(nil, rawget(backup, "backup_path"))
		end)

		it("puts the original back when the action fails", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			local success, err = backup:protect(function()
				helpers.write_file(note, "partial replacement\n")
				return false, "encryption failed"
			end)

			ok(not success)
			eq("encryption failed", err)
			eq({ "original body" }, read(note))
			eq(nil, rawget(backup, "backup_path"))
		end)

		it("puts the original back when the action raises", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			local success, err = pcall(function()
				backup:protect(function()
					error("boom")
				end)
			end)

			ok(not success)
			ok(tostring(err):find("boom") ~= nil)
			eq({ "original body" }, read(note))
		end)

		it("reports a failed recovery in place of the operation's error", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			rawset(backup, "restore", function()
				return false
			end)

			local success, err = backup:protect(function()
				return false, "encryption failed"
			end)

			ok(not success)
			eq("the replacement failed (encryption failed) and the original could not be restored", err)
		end)

		it("keeps the original exception when the recovery fails", function()
			local note = path("note.md.asc")
			helpers.write_file(note, "original body\n")

			local backup = NoteBackup.new(note)
			rawset(backup, "restore", function()
				return false
			end)

			local success, err = pcall(function()
				backup:protect(function()
					error("boom")
				end)
			end)

			ok(not success)
			ok(tostring(err):find("boom") ~= nil)
			ok(tostring(err):find("could not be restored") ~= nil)
		end)

		it("removes a partial new file when the action raises", function()
			local note = path("new.md.asc")
			local backup = NoteBackup.new(note)

			local success = pcall(function()
				backup:protect(function()
					helpers.write_file(note, "partial body\\n")
					error("boom")
				end)
			end)

			ok(not success)
			eq(0, vim.fn.filereadable(note))
		end)

		it("runs the action when there is nothing to keep", function()
			local note = path("note.md.asc")

			local backup = NoteBackup.new(note)

			local success = backup:protect(function()
				helpers.write_file(note, "fresh body\n")
				return true
			end)

			ok(success)
			eq({ "fresh body" }, read(note))
		end)
	end)
end)
