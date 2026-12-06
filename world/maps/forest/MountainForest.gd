extends "res://world/maps/forest/ForestSpawns.gd"
## Mountain Forest: an alpine valley (Dolomites look), 1000 x 1000 m, built entirely from code.
##
## PHASE 1 = terrain only. What is built here:
##   * the ground: a height grid (4 m spacing) cut into 10 x 10 mesh chunks, with vertex colours (grass, forest floor,
##     rock, snow, gravel, dirt road, lake bed) and one concave collision shape per chunk
##   * mountains all around (up to ~270 m above the valley floor), climbable on their lower slopes
##   * a deep lake, a river that flows into it, winding dirt roads, 3 gravel fishing beaches, an open meadow, 2 clearings
##   * water surfaces (world/maps/mountain_lake.gdshader), invisible walls on the 4 edges, spawn points
##
## PHASE 2 (vegetation): world/maps/ForestScatter.gd adds the oak / birch trees and the grass on top (assets/forest/...).
## The ground itself reads nothing from files: no textures, no meshes. When the real trees / textures / sounds arrive they are added on top
## (the lists OPEN_AREAS / BEACHES / ROADS below tell the tree scatter where NOT to plant).
##
## World space: the map is centred on (0, 0). x and z go from -500 to +500, water level y = 0.
## The main menu finds this scene by itself (world/maps/*.tscn) and names it from the file name: "Mountain Forest".

## الكود مقسم في world/maps/forest/ (سلسلة وراثة)
