--- Fragmention - Filter
--- @module "fragmention"
--- @license MIT License
--- @copyright 2026 Mickaël Canouil
--- @author Mickaël Canouil
--- @brief Hoist fragment attributes from empty marker spans to parent elements.
--- @description Moves .fragment class and fragment-index from empty inline
---   Spans to their parent <li>, <dd> and <blockquote> elements in RevealJS
---   presentations. Renames fragment-index to data-fragment-index on Table
---   cells/rows for compatibility with pandoc-ext/list-table.

-- ============================================================================
-- SCHEMA CHECK
-- ============================================================================

--- Load modules
local schema = require(quarto.utils.resolve_path('_vendor/quarto-wizard/schema.lua'):gsub('%.lua$', ''))
local check = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/schema-check.lua'):gsub('%.lua$', ''))

--- The schema check, built once and used for every document.
--- A schema that cannot be read is reported and the render carries on.
local checker = check.new(schema, 'fragmention')

-- ============================================================================
-- MODULE-LEVEL STATE
-- ============================================================================

--- Whether the table fragment CSS has already been injected.
--- Reset in the Meta pass so batch renders do not skip injection on later
--- documents that need it.
--- @type boolean
local css_injected = false

--- Whether Pandoc makes each list item at the current place a fragment.
--- Follows the writer option and the enclosing Divs during the hoist pass.
--- @type boolean
local incremental = false

-- ============================================================================
-- METADATA HANDLING
-- ============================================================================

--- Reset module-level state before processing a document.
--- @param meta pandoc.Meta
--- @return pandoc.Meta
local function read_meta(meta)
  css_injected = false
  checker:options(meta)
  checker:format('revealjs')
  return meta
end

-- ============================================================================
-- CSS INJECTION
-- ============================================================================

--- Inject CSS to collapse table fragment rows/cells until they become visible.
--- RevealJS hides fragments with opacity:0 but the row still occupies space
--- and shows borders, so collapse them entirely.
local function inject_table_fragment_css()
  if css_injected then
    return
  end
  css_injected = true
  quarto.doc.add_html_dependency({
    name = 'fragmention',
    version = '0.0.0',
    stylesheets = {},
  })
  quarto.doc.include_text('in-header', [[
<style>
.reveal table tbody tr.fragment:not(.visible) {
  border-color: transparent;
}
.reveal table tbody tr.fragment:not(.visible) td,
.reveal table tbody tr.fragment:not(.visible) th {
  border-color: transparent;
}
</style>
]])
end

-- ============================================================================
-- FORMAT DETECTION
-- ============================================================================

--- Check whether the current output format is RevealJS.
--- @return boolean
local function is_revealjs()
  return quarto.doc.is_format('revealjs')
end

-- ============================================================================
-- HTML BUILDING
-- ============================================================================

--- HTML special-character escape table for attribute values.
local HTML_ATTR_ESCAPES = {
  ['&'] = '&amp;',
  ['<'] = '&lt;',
  ['>'] = '&gt;',
  ['"'] = '&quot;',
}

--- Escape a string for use as an HTML attribute value.
--- @param value string
--- @return string
local function escape_html_attr(value)
  return (value:gsub('[&<>"]', HTML_ATTR_ESCAPES))
end

--- Check whether a Span is an empty fragment marker.
--- An empty fragment marker is a Span with the "fragment" class and no content.
--- @param span pandoc.Span
--- @return boolean
local function is_empty_fragment_span(span)
  return span.t == 'Span'
      and span.classes:includes('fragment')
      and #span.content == 0
end

--- HTML attribute names that are written without the `data-` prefix.
local HTML_ATTRIBUTES = {
  dir = true,
  lang = true,
  role = true,
  style = true,
  tabindex = true,
  title = true,
}

--- Give the name of an attribute in the page, as the Pandoc HTML writer does.
--- HTML names, `data-` names and `aria-` names stay as they are.
--- Other names get the `data-` prefix, so fragment-index becomes
--- data-fragment-index for RevealJS.
--- @param key string
--- @return string
local function html_attr_name(key)
  if HTML_ATTRIBUTES[key] or key:match('^data%-') or key:match('^aria%-') then
    return key
  end
  return 'data-' .. key
end

--- Build an HTML attribute string from the identifier, classes and attributes
--- of an element. The attributes are in the order of their names, so two renders
--- give the same page.
--- @param el pandoc.Span|pandoc.Header
--- @return string
local function build_attrs(el)
  local parts = {}

  if el.identifier ~= '' then
    table.insert(parts, 'id="' .. escape_html_attr(el.identifier) .. '"')
  end

  if #el.classes > 0 then
    table.insert(parts, 'class="' .. escape_html_attr(table.concat(el.classes, ' ')) .. '"')
  end

  local keys = {}
  for key in pairs(el.attributes) do
    table.insert(keys, key)
  end
  table.sort(keys)
  for _, key in ipairs(keys) do
    table.insert(parts, html_attr_name(key) .. '="' .. escape_html_attr(el.attributes[key]) .. '"')
  end

  return table.concat(parts, ' ')
end

--- Build an HTML opening tag with the attributes of an element.
--- @param tag string The element name (e.g. "li", "dd", "blockquote")
--- @param el pandoc.Span|pandoc.Header|nil The element, or nil for a bare tag
--- @return string
local function open_element(tag, el)
  local attrs = el and build_attrs(el) or ''
  if attrs == '' then
    return '<' .. tag .. '>'
  end
  return '<' .. tag .. ' ' .. attrs .. '>'
end

-- ============================================================================
-- MARKER DETECTION
-- ============================================================================

--- Detect whether an inline element is a "whitespace" token that should be
--- skipped after removing a leading empty fragment span. SoftBreak appears
--- when the marker span sits on its own line; LineBreak when explicit.
--- @param inline pandoc.Inline
--- @return boolean
local function is_whitespace_inline(inline)
  return inline.t == 'Space' or inline.t == 'SoftBreak' or inline.t == 'LineBreak'
end

--- Strip the leading empty fragment span and any subsequent whitespace tokens
--- from the first block of a list item or definition. Returns the resulting
--- Blocks list (a fresh copy).
--- @param item table List of Blocks (one list item or definition)
--- @return pandoc.Blocks
local function strip_leading_fragment(item)
  local blocks = pandoc.Blocks({})
  for i = 1, #item do
    blocks:insert(item[i])
  end

  local first_block = blocks[1]
  if not first_block then
    return blocks
  end
  if first_block.t ~= 'Plain' and first_block.t ~= 'Para' then
    return blocks
  end

  local inlines = pandoc.Inlines(first_block.content)
  if #inlines == 0 or not is_empty_fragment_span(inlines[1]) then
    return blocks
  end

  inlines:remove(1)
  while #inlines > 0 and is_whitespace_inline(inlines[1]) do
    inlines:remove(1)
  end

  if #inlines == 0 then
    blocks:remove(1)
  elseif first_block.t == 'Para' then
    blocks[1] = pandoc.Para(inlines)
  else
    blocks[1] = pandoc.Plain(inlines)
  end

  return blocks
end

--- Detect the leading fragment span on an item, if any.
--- @param item table List of Blocks
--- @return pandoc.Span|nil
local function get_item_fragment_span(item)
  local first_block = item[1]
  if not first_block then
    return nil
  end
  if first_block.t ~= 'Plain' and first_block.t ~= 'Para' then
    return nil
  end
  local inlines = first_block.content
  if #inlines == 0 then
    return nil
  end
  if is_empty_fragment_span(inlines[1]) then
    return inlines[1]
  end
  return nil
end

-- ============================================================================
-- LIST PROCESSING
-- ============================================================================

-- Only the tags of a marked list are raw HTML. The blocks between them stay
-- Pandoc blocks, so Quarto and Pandoc still resolve their cross-references,
-- citations, footnotes, shortcodes and maths.

--- The filter that hoists the markers, assigned below because lists nest.
--- @type table
local hoist_filter

--- HTML `type` of an ordered list, by Pandoc list style.
local ORDERED_LIST_TYPES = {
  Decimal = '1',
  Example = '1',
  LowerAlpha = 'a',
  UpperAlpha = 'A',
  LowerRoman = 'i',
  UpperRoman = 'I',
}

--- Hoist the markers in a run of blocks, with a given incremental state.
--- @param blocks pandoc.Blocks
--- @param state boolean Whether list items are incremental in these blocks
--- @return pandoc.Blocks
local function hoist_blocks(blocks, state)
  local outer = incremental
  incremental = state
  local hoisted = pandoc.Blocks(blocks):walk(hoist_filter)
  incremental = outer
  return hoisted
end

--- The paragraph `. . .`, which Pandoc reads as a pause.
local PAUSE = pandoc.Para({
  pandoc.Str('.'), pandoc.Space(), pandoc.Str('.'), pandoc.Space(), pandoc.Str('.'),
})

--- Write the tags of each heading that would start a slide as raw HTML.
--- Pandoc looks for these headings at the top level and inside Divs.
--- @param blocks pandoc.Blocks
--- @return pandoc.Blocks
local function protect_headings(blocks)
  local slide_level = PANDOC_WRITER_OPTIONS.slide_level or 6
  local result = pandoc.Blocks({})
  for _, block in ipairs(blocks) do
    if block.t == 'Header' and block.level <= slide_level then
      local tag = 'h' .. block.level
      result:insert(pandoc.RawBlock('html', open_element(tag, block)))
      result:insert(pandoc.Plain(block.content))
      result:insert(pandoc.RawBlock('html', '</' .. tag .. '>'))
    else
      if block.t == 'Div' then
        block.content = protect_headings(block.content)
      end
      result:insert(block)
    end
  end
  return result
end

--- Keep the blocks of an item inside its raw tags.
--- With raw tags, these blocks are at the top level of the slide, where a
--- heading or a rule starts a new slide and a pause hides the rest of the slide.
--- In a Pandoc list, a rule is a line and a pause hides the rest of the item.
--- @param blocks pandoc.Blocks
--- @return pandoc.Blocks
local function protect_blocks(blocks)
  local result = pandoc.Blocks({})
  for i, block in ipairs(blocks) do
    if block == PAUSE then
      local rest = pandoc.Blocks({ table.unpack(blocks, i + 1) })
      result:insert(pandoc.Div(rest, pandoc.Attr('', { 'fragment' })))
      break
    elseif block.t == 'HorizontalRule' then
      result:insert(pandoc.RawBlock('html', '<hr />'))
    else
      result:insert(block)
    end
  end
  return protect_headings(result)
end

--- Put raw tags around the blocks of an item, definition or block quote.
--- @param tag string The element name
--- @param marker pandoc.Span|nil The element whose attributes go on the tag
--- @param blocks pandoc.Blocks The content, without its marker
--- @return pandoc.Blocks
local function wrap_blocks(tag, marker, blocks)
  local result = pandoc.Blocks({ pandoc.RawBlock('html', open_element(tag, marker)) })
  result:extend(protect_blocks(hoist_blocks(blocks, incremental)))
  result:insert(pandoc.RawBlock('html', '</' .. tag .. '>'))
  return result
end

--- Give the marker of an item that has none: in an incremental list, the
--- fragment that Pandoc would give it.
--- @return pandoc.Span|nil
local function get_default_marker()
  if incremental then
    return pandoc.Span({}, pandoc.Attr('', { 'fragment' }))
  end
  return nil
end

--- Put raw tags around an item or definition, and hoist its marker onto them.
--- @param tag string The element name
--- @param item table List of Blocks
--- @return pandoc.Blocks
local function hoist_item(tag, item)
  local marker = get_item_fragment_span(item) or get_default_marker()
  return wrap_blocks(tag, marker, strip_leading_fragment(item))
end

--- Check whether an item of a list has a marker of its own.
--- @param items table List of items (each is a list of Blocks)
--- @return boolean
local function has_marked_item(items)
  for _, item in ipairs(items) do
    if get_item_fragment_span(item) then
      return true
    end
  end
  return false
end

--- Hoist the markers of a BulletList or OrderedList onto its `<li>`.
--- @param open string The opening tag of the list
--- @param close string The closing tag of the list
--- @param items table List of items (each is a list of Blocks)
--- @return pandoc.Blocks
local function hoist_list(open, close, items)
  local result = pandoc.Blocks({ pandoc.RawBlock('html', open) })
  for _, item in ipairs(items) do
    result:extend(hoist_item('li', item))
  end
  result:insert(pandoc.RawBlock('html', close))
  return result
end

--- Build the opening tag of an OrderedList, as the Pandoc HTML writer does.
--- @param list pandoc.OrderedList
--- @return string
local function open_ordered_list(list)
  local parts = { '<ol' }
  if list.style == 'Example' then
    table.insert(parts, 'class="example"')
  end
  if list.start ~= 1 then
    table.insert(parts, 'start="' .. list.start .. '"')
  end
  local html_type = ORDERED_LIST_TYPES[list.style]
  if html_type then
    table.insert(parts, 'type="' .. html_type .. '"')
  end
  return table.concat(parts, ' ') .. '>'
end

--- Hoist the markers of a DefinitionList onto its `<dd>`.
--- @param items table List of {term, definitions} pairs
--- @return pandoc.Blocks
local function hoist_definition_list(items)
  local result = pandoc.Blocks({ pandoc.RawBlock('html', '<dl>') })
  for _, item in ipairs(items) do
    result:extend(wrap_blocks('dt', get_default_marker(), pandoc.Blocks({ pandoc.Plain(item[1]) })))
    for _, definition in ipairs(item[2]) do
      result:extend(hoist_item('dd', definition))
    end
  end
  result:insert(pandoc.RawBlock('html', '</dl>'))
  return result
end

--- Check whether any definition in a DefinitionList has a marker.
--- @param items table List of {term, definitions} pairs
--- @return boolean
local function has_marked_definition(items)
  for _, item in ipairs(items) do
    if has_marked_item(item[2]) then
      return true
    end
  end
  return false
end

--- Give the incremental state inside an element, as the Pandoc HTML writer
--- does for a Div.
--- @param classes pandoc.List The classes of the element
--- @return boolean
local function get_inner_state(classes)
  if classes:includes('notes') then
    return false
  end
  if classes:includes('incremental') then
    return true
  end
  return incremental and not classes:includes('nonincremental')
end

--- Hoist the markers of each block, and keep one block for one block.
--- A list with raw tags is several blocks, so it goes in a Div.
--- @param blocks pandoc.Blocks
--- @param state boolean Whether list items are incremental in these blocks
--- @return pandoc.Blocks
local function hoist_cells(blocks, state)
  local cells = pandoc.Blocks({})
  for _, block in ipairs(blocks) do
    local hoisted = hoist_blocks({ block }, state)
    cells:insert(#hoisted == 1 and hoisted[1] or pandoc.Div(hoisted))
  end
  return cells
end

--- Check whether Quarto can put each block of a Div in a layout cell of its
--- own.
--- @param div pandoc.Div
--- @return boolean
local function has_cells(div)
  local attributes = div.attributes
  return attributes['layout'] ~= nil
      or attributes['layout-ncol'] ~= nil
      or attributes['layout-nrow'] ~= nil
      or div.classes:includes('cell-output-display')
end

--- Hoist the markers inside a Div.
--- A figure does not show its layout to a user filter, so the blocks of every
--- figure are kept as cells.
--- @param div pandoc.Div
--- @return pandoc.Div
local function hoist_div(div)
  local state = get_inner_state(div.classes)
  if div.attributes['__quarto_custom_type'] == 'FloatRefTarget' then
    for _, slot in ipairs(div.content) do
      slot.content = hoist_cells(slot.content, state)
    end
  elseif has_cells(div) then
    div.content = hoist_cells(div.content, state)
  else
    div.content = hoist_blocks(div.content, state)
  end
  return div
end

-- ============================================================================
-- TABLE PROCESSING
-- ============================================================================

--- Rename fragment-index to data-fragment-index on an Attr object.
--- @param attr pandoc.Attr
--- @return boolean Whether a rename occurred
local function fix_fragment_attr(attr)
  local idx = attr.attributes['fragment-index']
  if idx then
    attr.attributes['fragment-index'] = nil
    attr.attributes['data-fragment-index'] = idx
    return true
  end
  return false
end

--- Process a Table to rename fragment-index on cells and rows.
--- Ensures compatibility with pandoc-ext/list-table which transfers
--- empty span attributes to table elements but does not add the data- prefix.
--- @param el pandoc.Table
--- @return pandoc.Table|nil
local function process_table(el)
  local changed = false

  local function process_rows(rows)
    for _, row in ipairs(rows) do
      if row.attr and row.attr.classes:includes('fragment') then
        checker:attributes(row.attr.attributes, 'fragment')
        if fix_fragment_attr(row.attr) then
          changed = true
        end
      end
      for _, cell in ipairs(row.cells) do
        if cell.attr and cell.attr.classes:includes('fragment') then
          checker:attributes(cell.attr.attributes, 'fragment')
          if fix_fragment_attr(cell.attr) then
            changed = true
          end
        end
      end
    end
  end

  process_rows(el.head.rows)
  for _, body in ipairs(el.bodies) do
    process_rows(body.head)
    process_rows(body.body)
  end
  if el.foot then
    process_rows(el.foot.rows)
  end

  if changed then
    inject_table_fragment_css()
    return el
  end
  return nil
end

--- Check a Span or Div carrying the `fragment` class against the schema.
--- @param el pandoc.Span|pandoc.Div
local function check_fragment_element(el)
  if el.classes:includes('fragment') then
    checker:element(el)
  end
end

-- ============================================================================
-- HOIST PASS
-- ============================================================================

-- A handler that hoists its own content returns false, so the walk does not
-- visit that content again.
hoist_filter = {
  traverse = 'topdown',
  Div = function(el)
    return hoist_div(el), false
  end,
  BlockQuote = function(el)
    local marker = get_item_fragment_span(el.content)
    if marker then
      return wrap_blocks('blockquote', marker, strip_leading_fragment(el.content)), false
    end
  end,
  BulletList = function(el)
    if has_marked_item(el.content) then
      return hoist_list('<ul>', '</ul>', el.content), false
    end
  end,
  OrderedList = function(el)
    if has_marked_item(el.content) then
      return hoist_list(open_ordered_list(el), '</ol>', el.content), false
    end
  end,
  DefinitionList = function(el)
    if has_marked_definition(el.content) then
      return hoist_definition_list(el.content), false
    end
  end,
  Table = process_table,
}

--- Hoist the markers inside a callout or a tabset with an incremental state of
--- its own. Quarto hides the classes of these elements from the Div handler.
--- @param el table The Callout or Tabset node
--- @param parts table The tables whose `content` holds the blocks
--- @return table|nil
local function hoist_node(el, parts)
  local classes = el.attr.classes
  if not is_revealjs()
      or not (classes:includes('incremental') or classes:includes('nonincremental')) then
    return nil
  end
  for _, part in ipairs(parts) do
    part.content = hoist_blocks(quarto.utils.as_blocks(part.content), get_inner_state(classes))
  end
  return el
end

--- Hoist the markers of the whole document, in RevealJS only.
--- @param doc pandoc.Pandoc
--- @return pandoc.Pandoc|nil
local function hoist_document(doc)
  if not is_revealjs() then
    return nil
  end
  doc.blocks = hoist_blocks(doc.blocks, PANDOC_WRITER_OPTIONS.incremental)
  return doc
end

-- ============================================================================
-- FILTER ENTRY POINT
-- ============================================================================

return check.guard(checker, {
  {
    Meta = read_meta,
  },
  {
    -- Runs before the list pass consumes the empty marker spans, so each
    -- fragment element is checked once, whether or not the filter rewrites it.
    Span = check_fragment_element,
    Div = check_fragment_element,
  },
  {
    Callout = function(el)
      return hoist_node(el, { el })
    end,
    Tabset = function(el)
      local tabs = {}
      for i = 1, #el.tabs do
        tabs[i] = el.tabs[i]
      end
      return hoist_node(el, tabs)
    end,
  },
  {
    Pandoc = hoist_document,
  },
})
