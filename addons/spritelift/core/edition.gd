@tool
extends RefCounted
## Which edition this is. The build script sets FULL to false for Spritelift Lite, which leaves
## out outline.gd, align.gd, sprite_frames.gd and cli.gd.

const FULL: bool = false
