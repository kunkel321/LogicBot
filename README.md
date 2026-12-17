# LogicBot
~a step logic sequencing game~

Program the little robot to light up all the indicated posts.

I asked Claude AI to make me a cool game.  This is one of the ideas it had.  The code (AHK V2) is all AI-generated.
-----------------

From code comments:
  LogicBot  --  v1.1
  A LightBot-style programming puzzle for the AC2 suite.

  You don't drive the bot.  You WRITE A PROGRAM and then watch it run.
  Fill the MAIN track with instructions, hit Run, and the bot executes them
  one at a time.  Light every blue tile to finish the level.

  MAIN is short on purpose.  P1 and P2 are sub-procedures -- a procedure can
  call itself, which is how a 3-instruction program walks a 12-tile corridor.

  INSTRUCTIONS
    Forward   walk one tile, but ONLY onto a tile at the same height
    Turn L/R  rotate in place 90 degrees
    Jump      hop UP exactly one level, or DROP DOWN any number of levels
    Light     toggle the light on the tile you're standing on
    P1 / P2   run that procedure (recursion allowed -- tail calls are free)

    A move that can't happen is harmless: the bot just bumps and continues.

  MOUSE
    Click a palette icon ....... appends it to the active track
    Drag a palette icon ........ drops it into a specific slot
    Drag a slot ................ reorders / moves between tracks
    Drag a slot off the tracks .. deletes it
    Click a filled slot ........ deletes it
    Click an empty slot ........ makes that track active
    Rotate buttons (board) ..... quarter-turn the camera CCW / CW
