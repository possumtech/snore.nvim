local patch = require("rummy.patch")

describe("rummy.patch", function()

  it("parses a single hunk", function()
    local text = table.concat({
      "--- a/file.lua",
      "+++ b/file.lua",
      "@@ -1,3 +1,3 @@",
      " hello",
      "-world",
      "+earth",
      " foo",
    }, "\n")

    local hunks = patch.parse(text)
    assert.are.equal(1, #hunks)
    local h = hunks[1]
    assert.are.equal(1, h.old_start)
    assert.are.equal(3, h.old_count)
    assert.are.equal(1, h.new_start)
    assert.are.equal(3, h.new_count)
    assert.are.equal(4, #h.lines)
    assert.are.equal(" ", h.lines[1].op)
    assert.are.equal("hello", h.lines[1].text)
    assert.are.equal("-", h.lines[2].op)
    assert.are.equal("world", h.lines[2].text)
    assert.are.equal("+", h.lines[3].op)
    assert.are.equal("earth", h.lines[3].text)
    assert.are.equal(" ", h.lines[4].op)
    assert.are.equal("foo", h.lines[4].text)
  end)

  it("parses multiple hunks", function()
    local text = table.concat({
      "--- a/file.lua",
      "+++ b/file.lua",
      "@@ -1,2 +1,2 @@",
      " alpha",
      "-beta",
      "+bravo",
      "@@ -10,2 +10,2 @@",
      " gamma",
      "-delta",
      "+echo",
    }, "\n")

    local hunks = patch.parse(text)
    assert.are.equal(2, #hunks)
    assert.are.equal(1, hunks[1].old_start)
    assert.are.equal(10, hunks[2].old_start)
  end)

  it("applies a simple replacement", function()
    local original = { "hello", "world", "foo" }
    local hunks = patch.parse(table.concat({
      "--- a/f",
      "+++ b/f",
      "@@ -1,3 +1,3 @@",
      " hello",
      "-world",
      "+earth",
      " foo",
    }, "\n"))

    local result, err = patch.apply(original, hunks)
    assert.is_nil(err)
    assert.are.same({ "hello", "earth", "foo" }, result)
  end)

  it("applies an addition", function()
    local original = { "a", "b" }
    local hunks = patch.parse(table.concat({
      "--- a/f",
      "+++ b/f",
      "@@ -1,2 +1,3 @@",
      " a",
      "+c",
      " b",
    }, "\n"))

    local result, err = patch.apply(original, hunks)
    assert.is_nil(err)
    assert.are.same({ "a", "c", "b" }, result)
  end)

  it("returns error on context mismatch", function()
    local original = { "hello", "world" }
    local hunks = patch.parse(table.concat({
      "--- a/f",
      "+++ b/f",
      "@@ -1,2 +1,2 @@",
      " hello",
      "-WRONG",
      "+fixed",
    }, "\n"))

    local result, err = patch.apply(original, hunks)
    assert.is_nil(result)
    assert.is_not_nil(err)
    assert.is_not_nil(err:match("mismatch"))
  end)

  it("returns error on empty patch", function()
    local result, err = patch.apply_patch("hello\n", "no hunks here")
    assert.is_nil(result)
    assert.is_not_nil(err)
    assert.is_not_nil(err:match("No hunks"))
  end)

  it("apply_patch convenience works end to end", function()
    local original = "hello\nworld\nfoo\n"
    local diff_text = table.concat({
      "--- a/file.txt",
      "+++ b/file.txt",
      "@@ -1,3 +1,3 @@",
      " hello",
      "-world",
      "+earth",
      " foo",
    }, "\n")

    local result, err = patch.apply_patch(original, diff_text)
    assert.is_nil(err)
    assert.are.equal("hello\nearth\nfoo\n", result)
  end)
end)
