# The home page's colourway hero (components/colourway_hero.html.slv)
class ColourwayHeroComponent < Component
  family: Hash

  # The CSS selectors that pair the n-th swatch, once checked, with the n-th
  # panel: one per colourway
  def selectors
    count = @family["ways"].length
    (1 .. count).map { |n| ".cw:has(.swatch:nth-of-type(#{n}) input:checked) .cw-panel:nth-child(#{n})" }.join(", ")
  end
end
