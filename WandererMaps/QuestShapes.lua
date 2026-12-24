local _, ns = ...

-- Shapes of quest areas taken by hand, for the quests the game draws on its map but never says where when it is asked (an
-- area that crosses itself, with a point). By map, then by quest: polygons, each a list of x, y, x, y... in percents of the
-- map (left to right, top to bottom). Filled on the atlas' grid, smoothed and drawn as the others are, with nothing asked of
-- the game; only while the quest is not done.
ns.QuestShapes = {
	-- Alterac Mountains: "You're a Mean One..." (the Greench's treats): the crescent south of the ruins, and the island to the north-west.
	[1416] = {
		[7043] = {
			{ 31.3, 57.8, 33.5, 59.0, 36.4, 61.5, 39.4, 63.6, 43.1, 65.2, 46.8, 63.6, 49.6, 62.5, 50.7, 67.3, 50.1, 70.4, 46.8, 72.1,
				41.6, 73.2, 37.9, 73.4, 33.9, 71.5, 32.4, 68.4, 30.9, 61.2 },
			{ 31.8, 44.5, 32.1, 48.4, 31.1, 52.8, 29.9, 54.3, 29.6, 53.7, 30.4, 49.5 },
		},
	},
}
