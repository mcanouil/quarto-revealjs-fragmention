--- Move a marker span at the start of a cell to the cell, or to its row when
--- the span has the class `row`, as pandoc-ext/list-table does.
function Table(el)
  for _, row in ipairs(el.bodies[1].body) do
    for _, cell in ipairs(row.cells) do
      local inlines = cell.contents[1].content
      local span = inlines[1]
      if span.t == 'Span' and #span.content == 0 then
        local classes = span.classes:filter(function(class) return class ~= 'row' end)
        local target = #classes < #span.classes and row or cell
        target.attr = pandoc.Attr(span.identifier, classes, span.attributes)
        inlines:remove(1)
      end
    end
  end
  return el
end
