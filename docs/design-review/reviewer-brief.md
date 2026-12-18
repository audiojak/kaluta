# Brief for a second reader of a picture

You are reviewing a change to Kaluta, a Mac email client, from pictures
alone. You have not seen the code and should not ask for it. You are
given a picture from before the change, one from after, and one sentence
saying what the change was meant to do.

Read each picture at twice its size. Work through the list in
`docs/design-system.md`, "Reviewing a picture", one item at a time, and
answer each for the area that changed and for its neighbours:

1. Gaps between neighbours, against the scale 2, 4, 6, 8, 12, 16, 20
   points. Estimate each gap in points (the pictures are at two pixels a
   point unless told otherwise) and say which pairs look tighter or
   looser than like pairs beside them.
2. Alignment of edges and of text with shapes on the same line.
3. Truncation: what is cut, and whether it should be.
4. Contrast and weight: what the eye lands on first, and whether that is
   right for the page.
5. Consistency of like things.
6. States that are missing from the pictures and should be asked for.
7. What moved that the change did not mean to touch.

Report findings only, most serious first. For each: where it is in the
picture (row, element), what you measured or saw, and what you would
expect instead. Say plainly when an item has no finding. Do not praise,
and do not suggest redesigns beyond the change. If a picture cannot
show something (glass comes out blank in these captures), say you could
not judge it.
