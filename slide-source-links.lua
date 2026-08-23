-- 为 Quarto Reveal.js 的每张幻灯片添加“编辑本页”链接。
--
-- YAML 接口：
-- slide-source-links:
--   show: true                              # false 时完全不生成链接
--   source-file: projectiveMemory2D_slides.qmd
--   editor: vscode                          # vscode、cursor 或 file
--   label: "编辑本页"

local enabled = false
local source_file = ""
local editor = "vscode"
local label = "编辑本页"
local slide_lines = {}
local slide_index = 0

local function text(value, default)
  if value == nil then
    return default
  end
  local result = pandoc.utils.stringify(value)
  if result == "" then
    return default
  end
  return result
end

local function boolean(value, default)
  if value == nil then
    return default
  end
  local value_text = string.lower(pandoc.utils.stringify(value))
  return value_text == "true" or value_text == "yes" or value_text == "1"
end

local function absolute_path(path)
  if path:sub(1, 1) == "/" then
    return path
  end
  return pandoc.system.get_working_directory() .. "/" .. path
end

local function scan_slide_lines(path)
  local lines = {}
  local handle = io.open(path, "r")
  if handle == nil then
    return lines
  end

  local inside_fence = false
  local fence_marker = nil
  local line_number = 0

  for line in handle:lines() do
    line_number = line_number + 1

    local marker = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
    if marker ~= nil then
      if not inside_fence then
        inside_fence = true
        fence_marker = marker:sub(1, 1)
      elseif marker:sub(1, 1) == fence_marker then
        inside_fence = false
        fence_marker = nil
      end
    elseif not inside_fence and line:match("^##%s+") then
      table.insert(lines, line_number)
    end
  end

  handle:close()
  return lines
end

local function javascript_string(value)
  return value
    :gsub("\\", "\\\\")
    :gsub('"', '\\"')
    :gsub("\r", "\\r")
    :gsub("\n", "\\n")
end

function Meta(meta)
  local config = meta["slide-source-links"]
  if config == nil then
    enabled = false
    return meta
  end

  if type(config) == "boolean" then
    enabled = config
  else
    enabled = boolean(config.show, true)
    source_file = text(config["source-file"], source_file)
    editor = string.lower(text(config.editor, editor))
    label = text(config.label, label)
  end

  if not enabled then
    return meta
  end

  if source_file == "" then
    source_file = quarto.doc.input_file
  end

  source_file = absolute_path(source_file)
  slide_lines = scan_slide_lines(source_file)
  return meta
end

function Pandoc(document)
  if not enabled then
    return document
  end

  -- Reveal 写出器不会稳定保留幻灯片标题上的自定义 data 属性。
  -- 因此在每个二级标题后插入一个隐藏标记，再由浏览器脚本寻找所属 section。
  local blocks_with_markers = pandoc.List()
  for _, block in ipairs(document.blocks) do
    blocks_with_markers:insert(block)
    if block.t == "Header" and block.level == 2 then
      slide_index = slide_index + 1
      local line_number = slide_lines[slide_index]
      if line_number ~= nil then
        local marker_attributes = {
          ["data-source-line"] = tostring(line_number)
        }
        blocks_with_markers:insert(
          pandoc.Div({}, pandoc.Attr("", { "slide-source-marker" }, marker_attributes))
        )
      end
    end
  end
  document.blocks = blocks_with_markers

  local script = string.format([[
<script>
(function () {
  const config = {
    file: "%s",
    editor: "%s",
    label: "%s"
  };

  function sourceHref(line) {
    const encodedFile = encodeURI(config.file)
      .replace(/#/g, "%%23")
      .replace(/\?/g, "%%3F");

    if (config.editor === "cursor") {
      return "cursor://file" + encodedFile + ":" + line;
    }
    if (config.editor === "file") {
      return "file://" + encodedFile + "#L" + line;
    }
    return "vscode://file" + encodedFile + ":" + line;
  }

  function addSourceLink(slide, line) {
    if (!slide || slide.querySelector(":scope > .slide-source-link")) return;

    const link = document.createElement("a");
    link.className = "slide-source-link";
    link.href = sourceHref(line);
    link.textContent = config.label;
    link.title = "打开源文件第 " + line + " 行";
    link.setAttribute("aria-label", link.title);
    link.setAttribute("data-preview-link", "false");
    link.addEventListener("click", function (event) {
      event.stopPropagation();
    });
    slide.appendChild(link);
  }

  document.querySelectorAll(".slide-source-marker[data-source-line]")
    .forEach(function (marker) {
      addSourceLink(marker.closest("section"), Number(marker.dataset.sourceLine));
    });

  addSourceLink(document.getElementById("title-slide"), 1);
})();
</script>
]], javascript_string(source_file), javascript_string(editor), javascript_string(label))

  table.insert(document.blocks, pandoc.RawBlock("html", script))
  return document
end
