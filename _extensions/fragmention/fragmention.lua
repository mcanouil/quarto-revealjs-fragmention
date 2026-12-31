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

--- Check whether a Span is an empty fragment marker.
--- An empty fragment marker is a Span with the "fragment" class and no content.
--- @param span pandoc.Span
--- @return boolean
local function is_empty_fragment_span(span)
  return span.t == 'Span'
      and span.classes:includes('fragment')
      and #span.content == 0
end

--- Options that keep an opening tag on one line.
local WRITER_OPTIONS = pandoc.WriterOptions({ wrap_text = 'wrap-none' })

--- Build an HTML opening tag, with the attributes as the Pandoc HTML writer
--- gives them: fragment-index becomes data-fragment-index for RevealJS.
--- @param tag string The element name (e.g. "li", "dd", "blockquote")
--- @param attr pandoc.Attr|nil The attributes, or nil for a bare tag
--- @return string
local function open_element(tag, attr)
  if not attr then
    return '<' .. tag .. '>'
  end
  local html = pandoc.write(pandoc.Pandoc({ pandoc.Div({}, attr) }), 'html', WRITER_OPTIONS)
  return '<' .. tag .. html:match('^<%w+([^>]*>)')
end

--- Build the opening tag of an OrderedList, as the Pandoc HTML writer does.
--- @param list pandoc.OrderedList
--- @return string
local function open_ordered_list(list)
  local empty = pandoc.OrderedList({ {} }, list.listAttributes)
  return pandoc.write(pandoc.Pandoc({ empty }), 'html', WRITER_OPTIONS):match('^<ol[^>]*>')
end

--- Put raw tags around blocks.
--- @param open string The opening tag
--- @param tag string The element name
--- @param blocks pandoc.Blocks|pandoc.Block[]
--- @return pandoc.Blocks
local function enclose(open, tag, blocks)
  local result = pandoc.Blocks({ pandoc.RawBlock('html', open) })
  result:extend(blocks)
  result:insert(pandoc.RawBlock('html', '</' .. tag .. '>'))
  return result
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

--- The attributes that Pandoc gives an item of an incremental list.
local FRAGMENT = pandoc.Attr('', { 'fragment' })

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

--- The slide level of the document, set before the markers are hoisted.
--- @type integer
local slide_level

--- The paragraph `. . .`, which Pandoc reads as a pause.
local PAUSE = pandoc.Para({
  pandoc.Str('.'), pandoc.Space(), pandoc.Str('.'), pandoc.Space(), pandoc.Str('.'),
})

--- Write the tags of each heading that would start a slide as raw HTML.
--- Pandoc looks for these headings at the top level and inside Divs.
--- @param blocks pandoc.Blocks
--- @return pandoc.Blocks
local function protect_headings(blocks)
  local result = pandoc.Blocks({})
  for _, block in ipairs(blocks) do
    if block.t == 'Header' and block.level <= slide_level then
      local tag = 'h' .. block.level
      result:extend(enclose(open_element(tag, block.attr), tag, { pandoc.Plain(block.content) }))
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
      result:insert(pandoc.Div(rest, FRAGMENT))
      break
    elseif block.t == 'HorizontalRule' then
      result:insert(pandoc.RawBlock('html', '<hr />'))
    else
      result:insert(block)
    end
  end
  return protect_headings(result)
end

--- Hoist the markers inside an item, definition, term or block quote, and put
--- its raw tags around it.
--- @param tag string The element name
--- @param marker pandoc.Span|nil The marker of the element
--- @param blocks pandoc.Blocks The content, without its marker
--- @return pandoc.Blocks
local function hoist_element(tag, marker, blocks)
  local attr = marker and marker.attr or incremental and FRAGMENT or nil
  return enclose(open_element(tag, attr), tag, protect_blocks(hoist_blocks(blocks, incremental)))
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

--- Hoist the marker of an item or definition onto its raw tags.
--- @param tag string The element name
--- @param item table List of Blocks
--- @return pandoc.Blocks
local function hoist_item(tag, item)
  return hoist_element(tag, get_item_fragment_span(item), strip_leading_fragment(item))
end

--- Hoist the markers of a BulletList or OrderedList onto its `<li>`.
--- @param open string The opening tag of the list
--- @param tag string The element name of the list
--- @param items table List of items (each is a list of Blocks)
--- @return pandoc.Blocks
local function hoist_list(open, tag, items)
  local blocks = pandoc.Blocks({})
  for _, item in ipairs(items) do
    blocks:extend(hoist_item('li', item))
  end
  return enclose(open, tag, blocks)
end

--- Hoist the markers of a DefinitionList onto its `<dd>`.
--- @param items table List of {term, definitions} pairs
--- @return pandoc.Blocks
local function hoist_definition_list(items)
  local blocks = pandoc.Blocks({})
  for _, item in ipairs(items) do
    blocks:extend(hoist_element('dt', nil, pandoc.Blocks({ pandoc.Plain(item[1]) })))
    for _, definition in ipairs(item[2]) do
      blocks:extend(hoist_item('dd', definition))
    end
  end
  return enclose('<dl>', 'dl', blocks)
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

--- Give the incremental state inside a Div, as the Pandoc HTML writer does.
--- @param classes pandoc.List The classes of the Div
--- @return boolean
local function get_inner_state(classes)
  if classes:includes('notes') then
    return false
  end
  return classes:includes('incremental') or (incremental and not classes:includes('nonincremental'))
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
    if get_item_fragment_span(el.content) then
      return hoist_item('blockquote', el.content), false
    end
  end,
  BulletList = function(el)
    if has_marked_item(el.content) then
      return hoist_list('<ul>', 'ul', el.content), false
    end
  end,
  OrderedList = function(el)
    if has_marked_item(el.content) then
      return hoist_list(open_ordered_list(el), 'ol', el.content), false
    end
  end,
  DefinitionList = function(el)
    if has_marked_definition(el.content) then
      return hoist_definition_list(el.content), false
    end
  end,
  Table = process_table,
}

--- Read the slide level and the incremental state that the writer uses.
--- Quarto 2 gives no number in `PANDOC_WRITER_OPTIONS.slide_level`, and the
--- default in `PANDOC_WRITER_OPTIONS.incremental`, so the metadata is read too.
--- @param meta pandoc.Meta
--- @return boolean state Whether list items are incremental in the document
local function read_writer_options(meta)
  local level = meta['slide-level'] and tonumber(pandoc.utils.stringify(meta['slide-level']))
  slide_level = tonumber(PANDOC_WRITER_OPTIONS.slide_level) or level or 2
  return PANDOC_WRITER_OPTIONS.incremental == true
    or (meta.incremental ~= nil and pandoc.utils.stringify(meta.incremental) == 'true')
end

--- Hoist the markers of the whole document, in RevealJS only.
--- @param doc pandoc.Pandoc
--- @return pandoc.Pandoc|nil
local function hoist_document(doc)
  if not is_revealjs() then
    return nil
  end
  doc.blocks = hoist_blocks(doc.blocks, read_writer_options(doc.meta))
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
    Pandoc = hoist_document,
  },
})
