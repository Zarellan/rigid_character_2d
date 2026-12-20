# RigidCharacter2D (Godot 4.8)

A base class for platformer characters that are real `RigidBody2D`s. You use it
like `CharacterBody2D`: extend it, set `velocity` (gravity, running and jumping are
all up to you), then call `move_and_slide()`.

The base class handles the physics part:

- **Slopes:** walks along them at a constant speed and doesn't slide when standing
  still. Anything steeper than `floor_max_angle` can't be climbed or jumped up.
  You slide down it like ice, and the top edge doesn't count as floor.
- **Snapping:** stays on the ground over crests, bumps and going downhill
  (`floor_snap_length`).
- **Step-up:** climbs small ledges, stairs and tile seams automatically
  (`max_step_height`).
- **Platforms:** rides AnimatableBody2D and rigid platforms, including elevators
  and seesaws, and keeps their momentum when you jump off.
- **Rigid bodies:** pushes crates and gets pushed by other bodies, and puts its
  weight on whatever it stands on. Jumping off a rigid body pushes it down.
  Bouncy bodies don't bounce the character, and rolling balls don't drag it along
  with their spin. A rigid body only counts as floor when it's really under the
  character: on the side of a ball you slide off and push it, you can't run over it.
  How hard a jump pushes the body down is set by `jump_push`.
- **Landings:** fast landings don't sink into the ground or hop back up, including
  on the hidden inner edges of polygons and tile maps.
- **Ghost collisions:** running along ground made of split polygons or tiles, the
  character doesn't snag on the hidden corners where the pieces meet.
- **Other characters:** stand on another `RigidCharacter2D`'s head, ride along when
  it walks, walk off or jump off it, and push each other.
- **Crushing:** the `crushed` signal tells you when the character gets squeezed
  (by a moving platform against the floor or a wall, for example). Light squishes
  are ignored.
- **Walls:** no sticking to walls in mid-air, and running into a wall or a too-steep
  slope stops right at it, even at very high speed.
- **Conveyors:** a StaticBody2D's `constant_linear_velocity` carries the character.
- **Any gravity direction:** flip `up_direction` (and your gravity) to walk on ceilings.
- **Shape changes:** swap or resize the collision shape at runtime (crouching, power-ups).
- **Impulses and teleports:** `apply_central_impulse()` and other velocity changes from
  other scripts are added to its movement, and moving it by code (respawns, portals)
  doesn't make it pop or lose a velocity you set.

## Setup

1. Copy `addons/rigid_character_2d/` into your project. There's no plugin to enable.
2. Make a script that extends it, put it on a `RigidBody2D` node, and add a
   `CollisionShape2D` child (a `CapsuleShape2D` works best).

```gdscript
extends RigidCharacter2D

@export var speed := 320.0
@export var acceleration := 2600.0
@export var jump_velocity := 640.0

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta    # or any gravity you want

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = -jump_velocity

	var direction := Input.get_axis("move_left", "move_right")
	velocity.x = move_toward(velocity.x, direction * speed, acceleration * delta)

	move_and_slide()
```

`demo/player.gd` is the same script, plus dropping down through one-way platforms.

## Tests

- `tests/test.tscn`: 73 checks. Run it with F6 and read the results in the Output panel.
- `tests/stress.tscn`: stress tests (physics rates from 30 to 240 Hz, tiny/huge/box/circle
  shapes, 0.05 to 500 kg, running at 2000 px/s, falling at 5000 px/s onto a 6 px
  platform, 40 characters in a pile, and minutes of random play over the whole level).
  It's quickest headless:
  `godot --headless --path . --fixed-fps 60 res://tests/stress.tscn`
  Environment variables pick what runs: `STRESS=rates,shapes,speed,crowd,fuzz`,
  `FUZZ_FRAMES=30000`, `SEED=5`, `TICKS=30` (physics rate for the random play).
- `tests/ball_fuzz.tscn`: 2 minutes of random play around the ball that prints
  anything odd: `godot --headless --path . --fixed-fps 60 res://tests/ball_fuzz.tscn`
- `tests/npc.gd`: a code-controlled character used by the tests, and also a
  minimal example of an AI character.
- The tests use their own copy of the level and player (`tests/test_level.tscn`,
  `tests/test_player.gd`), so you can change anything in `demo/` without
  breaking them.

## How `velocity` behaves

- **On the floor:** `velocity.x` is the speed along the ground, so slopes are
  handled for you, and `velocity.y` reads 0.
- **Leaving the floor:** give `velocity` an upward push (more than 40 px/s) to
  jump. This also works for springs and knockback set from other scripts. To
  leave it without going up (a dash off a ledge, grabbing a ladder), call
  `leave_floor()`.
- **Other scripts:** `apply_central_impulse()`, `apply_impulse()` or setting
  `linear_velocity` (explosions, bumpers) is added to `velocity` on the next
  step. Setting `linear_velocity` to zero stops it. Setting both `velocity` and
  `linear_velocity` to the same value counts once.
- **Platforms:** `velocity` is relative to the platform you're standing on. When
  you leave the platform, its velocity is added to yours.
- **Collisions:** `velocity` is refreshed every physics step with what really
  happened (stopped by a wall, hit by a crate) before your `_physics_process` runs.
- **Gravity:** the engine applies none. `get_gravity()` respects `gravity_scale`
  and Area2D gravity overrides. If gravity doesn't point down, set `up_direction`
  to match.

## API

Movement and state:

- `move_and_slide()`: call once per `_physics_process`
- `is_on_floor()`, `is_on_wall()`, `is_on_ceiling()`
- `get_floor_normal()`, `get_floor_angle()`, `get_floor_collider()`, `get_platform_velocity()`
- `get_wall_normal()`, `get_wall_direction()` (-1 left, 1 right, 0 none), `get_wall_collider()`
- `get_ceiling_normal()`
- `is_on_steep_slope()`, `get_steep_slope_normal()`: true while sliding down a slope
  that's too steep to stand on
- `get_squeeze_depth()`: how deep it's being squeezed right now (px)

Timing (coyote time, jump buffers, landing animations):

- `was_on_floor_recently(grace = 0.1)`: on the floor, or walked off a ledge less
  than `grace` seconds ago. False after a jump, so it can't give a second jump.
- `get_time_since_floor()`, `get_time_on_floor()`: seconds

Checks that don't move anything (AI, wall slides, crouching, ledges):

- `test_wall(direction, distance = 2)`: a wall within `distance` px on that side,
  even when not pushing into it
- `is_floor_ahead(direction, distance = 8, max_drop = -1)`: walkable ground just past
  its edge on that side. False at a ledge or a pit.
- `can_move_by(offset)`: true if it could move by `offset` without hitting anything

Actions:

- `drop_through_one_way(duration = 0.25)`: falls through the one-way platform you're
  standing on and returns true. Works with CollisionShape2D, CollisionPolygon2D and
  TileMapLayer.
- `leave_floor(duration = 0.1)`: lets go of the floor without an upward push
  (dashes, ladders, sideways knockback)
- `teleport(position, keep_velocity = false)`: respawns, checkpoints, portals.
  Setting `global_position` works too.

Signals: `landed(impact_speed)`, `left_floor`, `crushed(by)`, `hit_wall(normal)`,
`hit_ceiling(normal)`

Exports: `up_direction`, `floor_max_angle`, `floor_snap_length`, `max_step_height`,
`ride_platforms`, `platform_on_leave` (keep all / only the upward part / none of a
platform's velocity when leaving it), `apply_weight_to_floor`, `jump_push` (how hard
jumping off a rigid body pushes it down: 0 none, 1 a full physical push, default
0.25), and the Crush group:
`crush_by_depth`, `crush_depth`, `crush_by_weight`, `crush_mass_ratio`, `crush_time`

### Crushing

`crushed` fires once when either rule triggers for longer than `crush_time` (0.1 s):

- **Depth** (`crush_by_depth`): squeezed deeper than `crush_depth` (8 px). Good
  for moving platforms, pistons and doors.
- **Weight** (`crush_by_weight`): pressed against something by a rigid body at
  least `crush_mass_ratio` times heavier than itself (10×), however shallow the
  squeeze. Good for heavy boxes and boulders.

Both are on by default, and each can be switched off in the inspector. It works with
any physics body, with no setup needed per object. `by` is the thing doing the
squeezing (the moving one when there is one). The base class only reports it, so
your script decides what happens:

```gdscript
func _ready() -> void:
	crushed.connect(func(by: Object) -> void: respawn())
```

### Mechanics examples

Coyote time and a jump buffer:

```gdscript
var jump_buffer := 0.0

func _physics_process(delta: float) -> void:
	jump_buffer = 0.12 if Input.is_action_just_pressed("jump") else maxf(jump_buffer - delta, 0.0)
	if jump_buffer > 0.0 and was_on_floor_recently(0.1):
		velocity.y = -jump_velocity
		jump_buffer = 0.0
	...
```

Wall slide and wall jump:

```gdscript
var wall := get_wall_direction()
if not is_on_floor() and wall != 0 and velocity.y > 0.0:
	velocity.y = minf(velocity.y, 120.0)          # slide down slowly
	if Input.is_action_just_pressed("jump"):
		velocity = Vector2(-wall * 300.0, -jump_velocity)
```

An enemy that turns around at walls and ledges:

```gdscript
if test_wall(direction, 4.0) or not is_floor_ahead(direction):
	direction = -direction
```

Crouching (resize the shape, and only stand up when there's room):

```gdscript
var shape := $Collision.shape as CapsuleShape2D
if crouching:
	shape.height = 30.0
	$Collision.position.y = 11.0                  # keep the feet in place
elif shape.height < 52.0 and can_move_by(Vector2(0, -22)):
	shape.height = 52.0
	$Collision.position.y = 0.0
```

A dash that works off ledges:

```gdscript
if Input.is_action_just_pressed("dash"):
	leave_floor(0.15)
	velocity = Vector2(facing * 900.0, 0.0)
```

Knockback from anywhere (a spike, an explosion):

```gdscript
player.apply_central_impulse(Vector2(-400, -300) * player.mass)
```

### Steep slopes in your own logic

For example, no double jump while sliding:

```gdscript
if Input.is_action_just_pressed("jump") and not is_on_floor() \
		and not is_on_steep_slope() and air_jumps_left > 0:
	velocity.y = -jump_velocity
	air_jumps_left -= 1
```

## Notes

- **Seesaws and heavy characters:** the jump push is sized by how heavy the body is
  at the spot you jump from, so a heavy character doesn't slam the light tip of a
  seesaw. Raise `jump_push` for a springier seesaw, or set it to 0 for none. Jumping
  off a plank that's tipping down also carries some of that downward motion
  (`platform_on_leave`); `ADD_UPWARD_VELOCITY` keeps jumps full height there.
- **Pushing strength:** with `move_toward` and an acceleration, the push force is
  about `mass * acceleration`, so heavy crates feel heavy. Setting `velocity.x`
  straight to full speed pushes almost anything.
- **Moving platforms and heavy bodies:** a platform or a heavy rigid body that runs
  into the character can overlap it by a few px for a step before it's pushed out,
  as with any rigid body in Godot. If there's no room to push it out, the crush
  rules take over.
- **Step-up slowdown:** after stepping onto a ledge, the speed is briefly capped at
  180 px/s, then your code accelerates back up. Hitting a corner faster makes the
  physics bounce the body.
- **Standing on a ball:** it's like real life. If you stand still, the ball slowly
  rolls out from under you, and you can walk to keep your balance.
- **Forced settings:** at runtime the base class sets `lock_rotation`,
  `custom_integrator`, `contact_monitor`, `can_sleep = false`, friction 0, and an
  absorbent physics material (cancels other bodies' bounce).
