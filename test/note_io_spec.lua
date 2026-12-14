local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, setup, teardown = t.describe, t.it, t.before_each, t.setup, t.teardown
local eq = t.eq
local ok = t.ok

describe("note_io", function()
	before_each(function()
		helpers.restart(n)

		n.exec_lua(function(...)
			vim.g.memo_notes_dir = ...
			require("memo.config").setup()

			local crypto = require("memo.crypto")
			crypto.decrypt_to_stdout = function()
				vim.g.decrypt_calls = (vim.g.decrypt_calls or 0) + 1
				if vim.g.decrypt_cancel then
					return nil
				end
				if vim.g.decrypt_error then
					return nil, vim.g.decrypt_error
				end
				return { code = 0, stdout = vim.g.decrypt_output or "" }
			end

			crypto.encrypt_from_stdin = function(path, lines, bufnr, opts)
				vim.g.write_path = path
				vim.g.write_lines = lines
				vim.g.write_bufnr = bufnr
				vim.g.write_mode = opts and opts.mode
				vim.g.write_force_mode = opts and opts.force_mode
				if vim.g.write_error then
					return false, vim.g.write_error
				end
				if vim.g.write_cancel then
					return false
				end
				vim.fn.writefile(lines, path)
				return true
			end
		end, vim.env.NOTES_DIR)
	end)

	setup(function()
		helpers.setup_test_env()
	end)

	teardown(function()
		helpers.cleanup_test_env()
	end)

	describe("read_lines", function()
		it("does not decrypt a missing file", function()
			local path = vim.env.NOTES_DIR .. "/missing.md.asc"
			eq("", n.exec_lua([[return  require("memo.note_io").read_lines(..., 7) ]], path))
			eq(0, n.exec_lua("return vim.g.decrypt_calls or 0"))
		end)

		it("does not decrypt an empty file", function()
			local path = vim.env.NOTES_DIR .. "/empty.md.asc"
			helpers.write_file(path, "")
			eq("", n.exec_lua([[return  require("memo.note_io").read_lines(..., 7) ]], path))
			eq(0, n.exec_lua("return vim.g.decrypt_calls or 0"))
		end)

		it("returns decrypted output without splitting it", function()
			local path = vim.env.NOTES_DIR .. "/note.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_output = "one\ntwo" ]])
			eq("one\ntwo", n.exec_lua([[return  require("memo.note_io").read_lines(..., 7) ]], path))
			eq(1, n.exec_lua("return vim.g.decrypt_calls"))
		end)

		it("returns newline-terminated output unchanged", function()
			local path = vim.env.NOTES_DIR .. "/note.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_output = "one\ntwo\n" ]])
			eq("one\ntwo\n", n.exec_lua([[return  require("memo.note_io").read_lines(..., 7) ]], path))
		end)

		it("preserves interior and repeated blank lines", function()
			local path = vim.env.NOTES_DIR .. "/note.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_output = "one\n\ntwo\n\n" ]])
			eq("one\n\ntwo\n\n", n.exec_lua([[return  require("memo.note_io").read_lines(..., 7) ]], path))
		end)

		it("returns a decryption error unchanged", function()
			local path = vim.env.NOTES_DIR .. "/note.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_error = "bad passphrase" ]])
			local result = n.exec_lua(function(...)
				return (function(...)
					local text, err = require("memo.note_io").read_lines(...)
					return { text or vim.NIL, err or vim.NIL }
				end)(...)
			end, path)
			eq({ vim.NIL, "bad passphrase" }, result)
		end)

		it("keeps a dismissed prompt distinguishable from an error", function()
			local path = vim.env.NOTES_DIR .. "/note.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_cancel = true ]])
			local result = n.exec_lua(function(...)
				return (function(...)
					local text, err = require("memo.note_io").read_lines(...)
					return { text or vim.NIL, err or vim.NIL }
				end)(...)
			end, path)
			eq({ vim.NIL, vim.NIL }, result)
		end)
	end)

	describe("write_lines", function()
		it("passes the path, lines, buffer, and requested mode to encryption", function()
			local path = vim.env.NOTES_DIR .. "/written.md.asc"
			ok(
				n.exec_lua(
					[[return  require("memo.note_io").write_lines(..., { "one", "two" }, 17, { mode = "passphrase" }) ]],
					path
				) == true
			)
			eq(path, n.exec_lua("return vim.g.write_path"))
			eq({ "one", "two" }, n.exec_lua("return vim.g.write_lines"))
			eq(17, n.exec_lua("return vim.g.write_bufnr"))
			eq("passphrase", n.exec_lua("return vim.g.write_mode"))
			eq({ "one", "two" }, vim.fn.readfile(path))
		end)

		it("restores an existing file when encryption fails", function()
			local path = vim.env.NOTES_DIR .. "/existing.md.asc"
			helpers.write_file(path, "original\n")
			n.exec_lua([[ vim.g.write_error = "encryption failed" ]])
			local result =
				n.exec_lua([[return  { require("memo.note_io").write_lines(..., { "replacement" }, nil) } ]], path)
			eq({ false, "encryption failed" }, result)
			eq({ "original" }, vim.fn.readfile(path))
		end)

		it("removes a partial file when a new-file write fails", function()
			local path = vim.env.NOTES_DIR .. "/new.md.asc"
			n.exec_lua(function(...)
				require("memo.crypto").encrypt_from_stdin = function(path_arg)
					vim.fn.writefile({ "partial" }, path_arg)
					return false, "write failed"
				end
			end)
			local result = n.exec_lua(function(...)
				return (function(...)
					local success, err = require("memo.note_io").write_lines(..., { "content" }, nil)
					return { success, err or vim.NIL }
				end)(...)
			end, path)
			eq({ false, "write failed" }, result)
			eq(0, vim.fn.filereadable(path))
		end)

		it("restores an empty existing file when the replacement fails", function()
			local path = vim.env.NOTES_DIR .. "/empty.md.asc"
			helpers.write_file(path, "")
			n.exec_lua([[ vim.g.write_error = "write failed" ]])
			local result =
				n.exec_lua([[return  { require("memo.note_io").write_lines(..., { "replacement" }, nil) } ]], path)
			eq({ false, "write failed" }, result)
			eq(1, vim.fn.filereadable(path))
			eq(0, vim.fn.getfsize(path))
		end)
	end)

	describe("insert_lines", function()
		it("does nothing for empty lines", function()
			local path = vim.env.NOTES_DIR .. "/empty-insert.md.asc"

			local success = n.exec_lua([[return  require("memo.note_io").insert_lines(..., {}) ]], path)

			ok(success)
			eq(0, vim.fn.filereadable(path))
		end)

		it("appends by default with a blank separator", function()
			local path = vim.env.NOTES_DIR .. "/append.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_output = "existing" ]])

			local success = n.exec_lua([[return  require("memo.note_io").insert_lines(..., { "new" }, 17) ]], path)

			ok(success)
			eq({ "existing", "", "new" }, n.exec_lua("return vim.g.write_lines"))
			eq(17, n.exec_lua("return vim.g.write_bufnr"))
		end)

		it("preserves a destination containing only a blank line", function()
			local path = vim.env.NOTES_DIR .. "/blank-destination.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_output = "\n" ]])

			local success = n.exec_lua([[return require("memo.note_io").insert_lines(..., { "new" })]], path)

			ok(success)
			eq({ "", "new" }, n.exec_lua("return vim.g.write_lines"))
		end)

		it("prepends lines when requested", function()
			local path = vim.env.NOTES_DIR .. "/prepend.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_output = "existing\nline" ]])

			local success = n.exec_lua(
				[[return  require("memo.note_io").insert_lines(..., { "first", "second" }, nil, { prepend = true }) ]],
				path
			)

			ok(success)
			eq({ "first", "second", "", "existing", "line" }, n.exec_lua("return vim.g.write_lines"))
		end)

		it("keeps a blank line between a header entry and existing content", function()
			local source = n.api.nvim_get_current_buf()
			n.api.nvim_buf_set_lines(source, 0, -1, false, { "new entry" })
			local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
			vim.fn.writefile({ "# inbox", "", "old entry" }, destination)

			n.exec_lua(function(...)
				vim.g.decrypt_output = "# inbox\n\nold entry"
				local destination_arg, source_arg = ...
				require("memo.note_io").insert_lines(
					destination_arg,
					{ "new entry" },
					source_arg,
					{ target_header = "# inbox" }
				)
			end, destination, source)

			eq({ "# inbox", "new entry", "", "old entry" }, vim.fn.readfile(destination))
		end)

		it("separates a header entry when the existing content has no blank line", function()
			local source = n.api.nvim_get_current_buf()
			n.api.nvim_buf_set_lines(source, 0, -1, false, { "new entry" })
			local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
			vim.fn.writefile({ "# inbox", "old entry" }, destination)

			n.exec_lua(function(...)
				vim.g.decrypt_output = "# inbox\nold entry"
				local destination_arg, source_arg = ...
				require("memo.note_io").insert_lines(
					destination_arg,
					{ "new entry" },
					source_arg,
					{ target_header = "# inbox" }
				)
			end, destination, source)

			eq({ "# inbox", "new entry", "", "old entry" }, vim.fn.readfile(destination))
		end)

		it("inserts below the first of two target headers", function()
			local source = n.api.nvim_get_current_buf()
			n.api.nvim_buf_set_lines(source, 0, -1, false, { "new entry" })
			local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
			vim.fn.writefile({ "# inbox", "", "second", "# inbox", "", "first" }, destination)

			n.exec_lua(function(...)
				vim.g.decrypt_output = "# inbox\n\nsecond\n# inbox\n\nfirst"
				local destination_arg, source_arg = ...
				require("memo.note_io").insert_lines(
					destination_arg,
					{ "new entry" },
					source_arg,
					{ target_header = "# inbox" }
				)
			end, destination, source)

			eq({ "# inbox", "new entry", "", "second", "# inbox", "", "first" }, vim.fn.readfile(destination))
		end)

		it("ignores partial target header matches", function()
			local source = n.api.nvim_get_current_buf()
			n.api.nvim_buf_set_lines(source, 0, -1, false, { "new entry" })
			local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
			vim.fn.writefile({ "# inbox is here", "", "old entry" }, destination)

			n.exec_lua(function(...)
				vim.g.decrypt_output = "# inbox is here\n\nold entry"
				local destination_arg, source_arg = ...
				require("memo.note_io").insert_lines(
					destination_arg,
					{ "new entry" },
					source_arg,
					{ target_header = "# inbox" }
				)
			end, destination, source)

			eq({ "# inbox", "new entry", "", "# inbox is here", "", "old entry" }, vim.fn.readfile(destination))
		end)

		it("does not add padding already present in the selected source", function()
			local source = n.api.nvim_get_current_buf()
			n.api.nvim_buf_set_lines(source, 0, -1, false, { "", "new entry", "" })
			local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
			vim.fn.writefile({ "# inbox", "old entry" }, destination)

			n.exec_lua(function(...)
				vim.g.decrypt_output = "# inbox\nold entry"
				local destination_arg, source_arg = ...
				require("memo.note_io").insert_lines(destination_arg, { "", "new entry", "" }, source_arg, {
					target_header = "# inbox",
					padding = { top = 1, bottom = 1 },
				})
			end, destination, source)

			eq({ "# inbox", "", "new entry", "", "old entry" }, vim.fn.readfile(destination))
		end)

		it("separates a newly created target header from existing content", function()
			local source = n.api.nvim_get_current_buf()
			n.api.nvim_buf_set_lines(source, 0, -1, false, { "new entry" })
			local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
			vim.fn.writefile({ "old entry" }, destination)

			n.exec_lua(function(...)
				vim.g.decrypt_output = "old entry"
				local destination_arg, source_arg = ...
				require("memo.note_io").insert_lines(
					destination_arg,
					{ "new entry" },
					source_arg,
					{ target_header = "# inbox" }
				)
			end, destination, source)

			eq({ "# inbox", "new entry", "", "old entry" }, vim.fn.readfile(destination))
		end)

		it("uses an existing leading blank line as the target-header separator", function()
			local source = n.api.nvim_get_current_buf()
			n.api.nvim_buf_set_lines(source, 0, -1, false, { "new entry" })
			local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
			vim.fn.writefile({ "", "old entry" }, destination)

			n.exec_lua(function(...)
				vim.g.decrypt_output = "\nold entry"
				local destination_arg, source_arg = ...
				require("memo.note_io").insert_lines(
					destination_arg,
					{ "new entry" },
					source_arg,
					{ target_header = "# inbox" }
				)
			end, destination, source)

			eq({ "# inbox", "new entry", "", "old entry" }, vim.fn.readfile(destination))
		end)

		it("applies top and bottom padding to refiled content", function()
			local source = n.api.nvim_get_current_buf()
			n.api.nvim_buf_set_lines(source, 0, -1, false, { "move me" })

			local destination = vim.env.NOTES_DIR .. "/destination.md.asc"
			vim.fn.writefile({ "existing" }, destination)

			n.exec_lua(function(...)
				vim.g.decrypt_output = "existing"
				local destination_arg, source_arg = ...
				require("memo.note_io").insert_lines(
					destination_arg,
					{ "move me" },
					source_arg,
					{ padding = { top = 2, bottom = 1 } }
				)
			end, destination, source)

			eq({
				"existing",
				"",
				"",
				"move me",
				"",
			}, vim.fn.readfile(destination))
		end)
		it("uses the requested encryption mode for an empty destination", function()
			local path = vim.env.NOTES_DIR .. "/empty-destination.md.asc"
			helpers.write_file(path, "")

			local success = n.exec_lua(
				[[return  require("memo.note_io").insert_lines(..., { "new" }, nil, { mode = "passphrase" }) ]],
				path
			)

			ok(success)
			eq("passphrase", n.exec_lua("return vim.g.write_mode"))
		end)

		it("passes the requested encryption mode through for an existing destination", function()
			local path = vim.env.NOTES_DIR .. "/existing-destination.md.asc"
			helpers.write_file(path, "ciphertext")

			local success = n.exec_lua(
				[[return  require("memo.note_io").insert_lines(..., { "new" }, nil, { mode = "passphrase" }) ]],
				path
			)

			ok(success)
			eq("passphrase", n.exec_lua("return vim.g.write_mode"))
		end)

		it("does not overwrite a destination when reading fails", function()
			local path = vim.env.NOTES_DIR .. "/read-failure.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_error = "bad passphrase" ]])

			local result = n.exec_lua(function(...)
				return (function(path_arg)
					local success, err = require("memo.note_io").insert_lines(path_arg, { "new" })
					return { success, err }
				end)(...)
			end, path)

			eq({ false, "bad passphrase" }, result)
			eq(vim.NIL, n.exec_lua("return vim.g.write_path or vim.NIL"))
			eq({ "ciphertext" }, vim.fn.readfile(path))
		end)

		it("rejects a directory destination", function()
			local path = vim.env.NOTES_DIR .. "/destination-directory"
			vim.fn.mkdir(path)

			local result = n.exec_lua(function(...)
				return (function(path_arg)
					local success, err = require("memo.note_io").insert_lines(path_arg, { "new" })
					return { success, err }
				end)(...)
			end, path)

			ok(not result[1])
			ok(result[2]:find("destination is not a regular file", 1, true) ~= nil)
			eq(vim.NIL, n.exec_lua("return vim.g.write_path or vim.NIL"))
		end)

		it("restores the destination when the follow-up fails", function()
			local path = vim.env.NOTES_DIR .. "/insert-follow-up.md.asc"
			helpers.write_file(path, "ciphertext")
			n.exec_lua([[ vim.g.decrypt_output = "original" ]])

			local result = n.exec_lua(function(...)
				return (function(path_arg)
					local success, err = require("memo.note_io").insert_lines(path_arg, { "new" }, nil, {
						after = function()
							return false, "follow-up failed"
						end,
					})
					return { success, err }
				end)(...)
			end, path)

			eq({ false, "follow-up failed" }, result)
			eq({ "ciphertext" }, vim.fn.readfile(path))
		end)
	end)

	describe("follow-up writes", function()
		it("keeps the write when the follow-up succeeds", function()
			local path = vim.env.NOTES_DIR .. "/follow-up.md.asc"
			helpers.write_file(path, "original\n")

			local success = n.exec_lua(function(...)
				return (function(path_arg)
					return require("memo.note_io").write_lines(
						path_arg,
						{ "replacement" },
						nil,
						{ mode = "key" },
						function()
							vim.g.follow_up_ran = true
							return true
						end
					)
				end)(...)
			end, path)

			ok(success)
			ok(n.exec_lua("return vim.g.follow_up_ran") == true)
			eq({ "replacement" }, vim.fn.readfile(path))
			eq("", n.fn.glob((path:gsub("%.asc$", ".memo-backup-*.asc"))))
		end)

		it("restores the original when the follow-up fails", function()
			local path = vim.env.NOTES_DIR .. "/follow-up-fail.md.asc"
			helpers.write_file(path, "original\n")

			local result = n.exec_lua(function(...)
				return (function(path_arg)
					local success, err = require("memo.note_io").write_lines(
						path_arg,
						{ "replacement" },
						nil,
						{ mode = "key" },
						function()
							return false, "follow-up failed"
						end
					)
					return { success, err or vim.NIL, vim.fn.readfile(path_arg) }
				end)(...)
			end, path)

			eq({ false, "follow-up failed", { "original" } }, result)
			eq("", n.fn.glob((path:gsub("%.asc$", ".memo-backup-*.asc"))))
		end)

		it("removes a note it created when the follow-up fails", function()
			local path = vim.env.NOTES_DIR .. "/follow-up-new.md.asc"

			local result = n.exec_lua(function(...)
				return (function(path_arg)
					local success, err = require("memo.note_io").write_lines(
						path_arg,
						{ "replacement" },
						nil,
						{ mode = "key" },
						function()
							return false, "follow-up failed"
						end
					)
					return { success, err or vim.NIL, vim.fn.filereadable(path_arg) }
				end)(...)
			end, path)

			eq({ false, "follow-up failed", 0 }, result)
		end)

		it("restores the original when the follow-up raises", function()
			local path = vim.env.NOTES_DIR .. "/follow-up-raise.md.asc"
			helpers.write_file(path, "original\n")

			local result = n.exec_lua(function(...)
				return (function(path_arg)
					local ok_arg, err = pcall(function()
						require("memo.note_io").write_lines(
							path_arg,
							{ "replacement" },
							nil,
							{ mode = "key" },
							function()
								error("boom")
							end
						)
					end)
					return { ok_arg, tostring(err), vim.fn.readfile(path_arg) }
				end)(...)
			end, path)

			ok(not result[1])
			ok(result[2]:find("boom", 1, true) ~= nil)
			eq({ "original" }, result[3])
		end)
	end)

	describe("write protection", function()
		it("restores the original when replacement encryption fails", function()
			local path = vim.env.NOTES_DIR .. "/protected.md.asc"
			helpers.write_file(path, "original\n")
			n.exec_lua([[ vim.g.write_error = "failed" ]])
			local result = n.exec_lua(
				[[return  { require("memo.note_io").write_lines(..., { "replacement" }, nil, { mode = "key" }) } ]],
				path
			)
			eq({ false, "failed" }, result)
			eq({ "original" }, vim.fn.readfile(path))
		end)
		it("removes a new file when encryption is cancelled", function()
			local path = vim.env.NOTES_DIR .. "/cancelled.md.asc"
			n.exec_lua([[ vim.g.write_cancel = true ]])

			local result = n.exec_lua(function(...)
				return (function(...)
					local success, err = require("memo.note_io").write_lines(..., { "content" }, nil)
					return { success, err or vim.NIL }
				end)(...)
			end, path)

			eq({ false, vim.NIL }, result)
			eq(0, vim.fn.filereadable(path))
		end)

		it("restores an existing note when encryption raises", function()
			local path = vim.env.NOTES_DIR .. "/raised.md.asc"
			helpers.write_file(path, "original\n")
			n.exec_lua(function(...)
				require("memo.crypto").encrypt_from_stdin = function()
					error("boom")
				end
			end)

			local result = n.exec_lua(function(...)
				return (function(path_arg)
					return {
						pcall(function()
							require("memo.note_io").write_lines(path_arg, { "replacement" }, nil)
						end),
					}
				end)(...)
			end, path)

			ok(not result[1])
			ok(result[2]:find("boom", 1, true) ~= nil)
			eq({ "original" }, vim.fn.readfile(path))
		end)

		it("keeps the replacement and discards the backup after success", function()
			local path = vim.env.NOTES_DIR .. "/protected-success.md.asc"
			helpers.write_file(path, "original\n")

			local success = n.exec_lua(
				[[return  require("memo.note_io").write_lines(..., { "replacement" }, nil, { mode = "key" }) ]],
				path
			)

			ok(success)
			eq({ "replacement" }, vim.fn.readfile(path))
			eq("", n.fn.glob((path:gsub("%.asc$", ".memo-backup-*.asc"))))
		end)

		it("keeps the original in place when forcing the encryption mode", function()
			local path = vim.env.NOTES_DIR .. "/force-mode.md.asc"
			helpers.write_file(path, "original\n")
			n.exec_lua(function(...)
				local crypto = require("memo.crypto")
				local encrypt = crypto.encrypt_from_stdin

				crypto.encrypt_from_stdin = function(path_arg, ...)
					vim.g.existed_during_encrypt = vim.fn.filereadable(path_arg)
					return encrypt(path_arg, ...)
				end
			end)

			local success = n.exec_lua(
				[[return  require("memo.note_io").write_lines(..., { "replacement" }, nil, { mode = "key", force_mode = true }) ]],
				path
			)

			ok(success)
			eq(1, n.exec_lua("return vim.g.existed_during_encrypt"))
			ok(n.exec_lua("return vim.g.write_force_mode") == true)
			eq({ "replacement" }, vim.fn.readfile(path))
		end)

		it("reports backup cleanup failure without reporting the write as failed", function()
			local path = vim.env.NOTES_DIR .. "/backup-cleanup.md.asc"
			helpers.write_file(path, "original\n")
			n.exec_lua(function(...)
				local delete = vim.fn.delete
				local message = require("memo.message")
				message.warn = function(fmt, ...)
					vim.g.backup_warning = fmt:format(...)
				end
				vim.fn.delete = function(path_arg)
					if path_arg:find(".memo-backup-", 1, true) then
						return -1
					end
					return delete(path_arg)
				end
			end)

			local result = n.exec_lua(
				[[return  { require("memo.note_io").write_lines(..., { "replacement" }, nil, { mode = "key" }) } ]],
				path
			)

			ok(result[1])
			eq("note was written but its backup could not be removed", result[2])
			local backup_path = n.fn.glob((path:gsub("%.asc$", ".memo-backup-*.asc")))
			eq(
				"Memo: note was written but its backup could not be removed: " .. backup_path,
				n.exec_lua("return vim.g.backup_warning")
			)
			eq({ "replacement" }, vim.fn.readfile(path))
			ok(n.fn.glob((path:gsub("%.asc$", ".memo-backup-*.asc"))) ~= "")
		end)
	end)
end)
