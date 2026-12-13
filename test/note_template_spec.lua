local t = require("test.testutil")
local describe, it = t.describe, t.it
local eq = t.eq
local ok = t.ok
describe("note_template", function()
	local Template = require("memo.note_template")

	describe("resolve_template", function()
		it("resolves basic templates and markers", function()
			local config = { template = "## Title\n${cursor}" }
			local note_template = Template.new(config)
			local lines, cursor = note_template:resolve_template()

			eq({ "## Title", "" }, lines)
			eq({ 2, 0 }, cursor)
		end)

		it("sets default template with empty config", function()
			local config = {}
			local note_template = Template.new(config)
			local lines, cursor = note_template:resolve_template()

			eq({ "" }, lines)
			eq({ 1, 0 }, cursor)
		end)

		it("sets empty string when tempale is empty", function()
			local config = { template = "" }
			local note_template = Template.new(config)
			local lines, cursor = note_template:resolve_template()

			eq({ "" }, lines)
			eq({ 1, 0 }, cursor)
		end)

		it("places cursor correctly with empty spaces in template", function()
			local config = { template = "- [ ] ${cursor}" }
			local note_template = Template.new(config)
			local lines, pos = note_template:resolve_template()

			eq("- [ ] ", lines[1])
			eq({ 1, 6 }, pos)
		end)
	end)

	it("leaves ordinary pipes and percent signs literal", function()
		local lines = Template.new({ template = "a | %Y ${cursor}" }):resolve_template()
		eq({ "a | %Y " }, lines)
	end)

	it("expands date/time and source placeholders and supports escaping", function()
		local lines = Template.new({
			template = "${date:%Y} ${time:%H:%M} ${filename} ${filepath} ${capture} \\${date}",
			source_path = "/tmp/source file.md",
			source_line = 12,
		}):resolve_template()
		local line = assert(lines[1])
		ok(line:find(os.date("%Y"), 1, true) ~= nil)
		ok(line:find("%d%d:%d%d") ~= nil)
		ok(line:find("source file.md", 1, true) ~= nil)
		ok(line:find("#L12", 1, true) ~= nil)
		ok(line:find("${date}", 1, true) ~= nil)
	end)

	it("builds source context from a buffer and the earliest selected line", function()
		local bufnr = vim.api.nvim_create_buf(false, true)
		local path = vim.fn.tempname() .. ".md"
		vim.api.nvim_buf_set_name(bufnr, path)

		local lines = Template.for_buffer({
			template = "${filename} ${capture}",
			bufnr = bufnr,
			selection = {
				start = { 0, 5, 1, 0 },
				finish = { 0, 2, 1, 0 },
				linewise = false,
			},
		}):resolve_template()

		vim.api.nvim_buf_delete(bufnr, { force = true })
		local line = assert(lines[1])
		ok(line:find(vim.fn.fnamemodify(path, ":t"), 1, true) ~= nil)
		ok(line:find("#L2", 1, true) ~= nil)
	end)

	describe("insert_at_cursor", function()
		it("inserts a single line where the marker was", function()
			local note_template = Template.new({ template = "## Agenda\n- ${cursor}" })
			local lines, cursor = note_template:insert_at_cursor({ "todo item" })

			eq({ "## Agenda", "- todo item" }, lines)
			eq({ 2, 11 }, cursor)
		end)

		it("treats only the first cursor placeholder as the marker", function()
			local note_template = Template.new({ template = "before ${cursor} after ${cursor} tail" })
			local lines, cursor = note_template:insert_at_cursor({ "content" })

			eq({ "before content after ${cursor} tail" }, lines)
			eq({ 1, 14 }, cursor)
		end)

		it("keeps the text that follows the marker on the same line", function()
			local note_template = Template.new({ template = "## Agenda\n- ${cursor} tail" })
			local lines, cursor = note_template:insert_at_cursor({ "todo item" })

			eq({ "## Agenda", "- todo item tail" }, lines)
			eq({ 2, 11 }, cursor)
		end)

		it("starts a new line after multi-line content", function()
			local note_template = Template.new({ template = "## Agenda\n- ${cursor} tail" })
			local lines, cursor = note_template:insert_at_cursor({ "first", "second" })

			eq({ "## Agenda", "- first", "second", " tail" }, lines)
			eq({ 3, 6 }, cursor)
		end)

		it("inserts multi-line content on consecutive rows", function()
			local note_template = Template.new({ template = "## Agenda\n- ${cursor}" })
			local lines, cursor = note_template:insert_at_cursor({ "first", "second", "third" })

			eq({ "## Agenda", "- first", "second", "third" }, lines)
			eq({ 4, 5 }, cursor)
		end)

		it("inserts into the middle of a multi-line template", function()
			local note_template = Template.new({ template = "before ${cursor}\nafter" })
			local lines, cursor = note_template:insert_at_cursor({ "content" })

			eq({ "before content", "after" }, lines)
			eq({ 1, 14 }, cursor)
		end)

		it("returns the template unchanged without content", function()
			local note_template = Template.new({ template = "## Agenda\n- ${cursor}" })
			local lines, cursor = note_template:insert_at_cursor({})

			eq({ "## Agenda", "- " }, lines)
			eq({ 2, 2 }, cursor)
		end)

		it("returns the template unchanged when it has no cursor marker", function()
			local note_template = Template.new({ template = "## Agenda" })
			local lines, cursor = note_template:insert_at_cursor({ "todo item" })

			eq({ "## Agenda" }, lines)
			eq({ 1, 0 }, cursor)
		end)

		it("leaves the resolved template of the instance untouched", function()
			local note_template = Template.new({ template = "## Agenda\n- ${cursor}" })
			note_template:insert_at_cursor({ "todo item" })

			local lines, cursor = note_template:resolve_template()
			eq({ "## Agenda", "- " }, lines)
			eq({ 2, 2 }, cursor)
		end)
	end)

	describe("initial_content", function()
		it("returns the template when there is no selection", function()
			local note_template = Template.new({ template = "## Title\n${cursor}" })
			local lines, cursor = note_template:initial_content()

			eq({ "## Title", "" }, lines)
			eq({ 2, 0 }, cursor)
		end)

		it("inserts the selection at the marker", function()
			local note_template = Template.new({ template = "## Notes\n- ${cursor}" })
			local lines, cursor = note_template:initial_content({ "todo item" })

			eq({ "## Notes", "- todo item" }, lines)
			eq({ 2, 11 }, cursor)
		end)

		it("returns the selection alone when the template has no cursor marker", function()
			local note_template = Template.new({ template = "## Notes" })
			local lines, cursor = note_template:initial_content({ "first", "second" })

			eq({ "first", "second" }, lines)
			eq({ 2, 0 }, cursor)
		end)

		it("returns the template for an empty selection with a marker", function()
			local note_template = Template.new({ template = "## Notes\n- ${cursor}" })
			local lines, cursor = note_template:initial_content({})

			eq({ "## Notes", "- " }, lines)
			eq({ 2, 2 }, cursor)
		end)

		it("returns the empty selection alone when there is no cursor marker", function()
			local note_template = Template.new({ template = "## Notes" })
			local lines, cursor = note_template:initial_content({})

			eq({}, lines)
			eq({ 0, 0 }, cursor)
		end)

		it("defaults to an empty line for an empty template", function()
			local note_template = Template.new()
			local lines, cursor = note_template:initial_content()

			eq({ "" }, lines)
			eq({ 1, 0 }, cursor)
		end)
	end)
end)
