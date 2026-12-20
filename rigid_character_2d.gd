@icon("res://addons/rigid_character_2d/rigid_character_2d.svg")
class_name RigidCharacter2D
extends RigidBody2D
## repo Test
## repo test 2
## A base class for characters that are real [RigidBody2D]s, used like [CharacterBody2D].
##
## Extend it, set [member velocity] in [method Node._physics_process] (gravity,
## running, jumping: all yours), then call [method move_and_slide]:
## [codeblock]
## extends RigidCharacter2D
##
## func _physics_process(delta: float) -> void:
##     if not is_on_floor():
##         velocity += get_gravity() * delta
##     if Input.is_action_just_pressed("ui_accept") and is_on_floor():
##         velocity.y = -600.0
##     velocity.x = move_toward(velocity.x, Input.get_axis("ui_left", "ui_right") * 300.0, 2500.0 * delta)
##     move_and_slide()
## [/codeblock]
## The base class takes care of the rest: walking along slopes at a constant speed
## without sliding, snapping to the ground over crests and bumps, stepping up small
## ledges, riding moving platforms (kinematic and rigid), pushing and being pushed
## by other rigid bodies, and putting its weight on what it stands on.
##
## [b]Velocity on the floor:[/b] [code]velocity.x[/code] is the speed along the
## ground (slopes are handled for you) and [code]velocity.y[/code] reads 0. Set an
## upward velocity to leave the floor (jump). [member velocity] is relative to the
## platform you stand on; you keep the platform's momentum when you leave it.
##
## [b]Gravity:[/b] the engine applies none. Add it yourself, e.g. with
## [method PhysicsBody2D.get_gravity] (respects [member RigidBody2D.gravity_scale]
## and Area2D overrides) or any vector you like. If gravity doesn't point down,
## set [member up_direction] to match.
##
## [b]Pushing:[/b] how hard it pushes other bodies depends on how fast your code
## brings [member velocity] back after a collision. With [method @GlobalScope.move_toward]
## and an acceleration, the push force is about [code]mass * acceleration[/code],
## so heavy crates feel heavy. Setting [code]velocity.x[/code] straight to full
## speed pushes almost anything.
##
## At runtime these RigidBody2D settings are forced because the base class needs
## them: lock_rotation, custom_integrator (no engine gravity or damping),
## can_sleep = false, contact_monitor, and friction 0.

## Emitted when touching down. [param impact_speed] is how fast it was falling.
signal landed(impact_speed: float)
## Emitted when leaving the floor (jumping, walking off a ledge, launched...).
signal left_floor
## Emitted once when squeezed between two things from opposite sides (a moving
## platform pressing into the floor or a wall, a heavy crate on its head...)
## deeper than [member crush_depth] ([member crush_by_depth]), or by a body
## [member crush_mass_ratio] times heavier ([member crush_by_weight]), for longer
## than [member crush_time].
## [param by] is the body doing the squeezing (the moving one when possible).
## The base class only reports it: kill, respawn or push the character in your code.
signal crushed(by: Object)
## Emitted when it starts touching a wall (or a slope too steep to stand on).
signal hit_wall(normal: Vector2)
## Emitted when it bumps into a ceiling.
signal hit_ceiling(normal: Vector2)

## What happens to a platform's velocity when the character leaves it.
enum PlatformOnLeave {
	ADD_VELOCITY,         ## Keep all of the platform's momentum.
	ADD_UPWARD_VELOCITY,  ## Keep only the upward part (jumping off a rising elevator).
	DO_NOTHING,           ## Keep none of it.
}

const _MIN_SEPARATION_SPEED := 40.0 # px/s away from the floor counts as leaving it
const _GROUNDED_SEPARATION_SPEED := 150.0 # same, for kicks from collisions while standing
const _GROUND_PROBE_LENGTH := 2.0   # px, floor detection distance while airborne
const _LEAVE_FLOOR_LOCK := 0.1      # s, floor detection is ignored after leaving on purpose
const _SAFE_MARGIN := 0.08
const _STEP_FORWARD := 6.0          # px moved forward when stepping onto a ledge
const _STEP_BACKOFF := 4.0
const _STEP_MAX_SPEED := 180.0      # px/s right after a step (faster bounces off the corner)
const _CORNER_CHECK_ANGLE := deg_to_rad(30.0) # steeper floors get the corner check
const _RIGID_CLIMB_DOT := 0.3       # rigid surfaces facing up more than this can't be run up

## Which way is up. Floor, wall and ceiling checks and slopes are relative to it.
@export var up_direction: Vector2 = Vector2.UP:
	set(value):
		up_direction = value.normalized() if not value.is_zero_approx() else Vector2.UP
## Steepest slope that counts as floor. Steeper surfaces act like walls and
## can't be walked up.
@export_range(0, 89, 0.1, "radians_as_degrees") var floor_max_angle: float = deg_to_rad(50.0)
## How far down it snaps to stay on the ground (slope crests, going downhill,
## small steps down). 0 disables snapping.
@export_range(0, 64, 0.5, "or_greater", "suffix:px") var floor_snap_length: float = 14.0
## Ledges up to this height are stepped onto automatically instead of blocking
## (stairs, curbs, tile seams). 0 disables it.
@export_range(0, 64, 0.5, "or_greater", "suffix:px") var max_step_height: float = 10.0
## Move along with whatever it stands on (moving platforms, rigid bodies, seesaws,
## conveyor belts).
@export var ride_platforms: bool = true
## What happens to the platform's velocity when jumping or walking off it.
@export var platform_on_leave: PlatformOnLeave = PlatformOnLeave.ADD_VELOCITY
## Standing on a rigid body applies the character's weight to it.
@export var apply_weight_to_floor: bool = true
## How hard jumping off a rigid body (crate, seesaw, ball) pushes it down:
## 0 = not at all, 1 = a full physical push (the jump's whole momentum).
## Scaled by how heavy the body is at the spot you jump from, so the light tip
## of a seesaw doesn't get slammed by a heavy character.
@export_range(0.0, 1.0, 0.01) var jump_push: float = 0.25

@export_group("Crush")
## Rule 1, depth: crushed when squeezed deeper than [member crush_depth]
## (moving platforms, pistons, doors...).
@export var crush_by_depth: bool = true
## How deep (px) the character must be squeezed before it counts as crushed.
## Light squishes below this are ignored.
@export_range(0, 64, 0.5, "or_greater", "suffix:px") var crush_depth: float = 8.0
## Rule 2, weight: crushed when a rigid body at least [member crush_mass_ratio]
## times heavier presses it against something, however shallow the squeeze
## (a heavy box resting on its head).
@export var crush_by_weight: bool = true
## How many times heavier than the character a rigid body must be for rule 2.
@export_range(1.0, 1000.0, 0.5, "or_greater") var crush_mass_ratio: float = 10.0
## How long the squeeze must last (seconds) before [signal crushed] fires.
@export_range(0.0, 1.0, 0.01, "or_greater", "suffix:s") var crush_time: float = 0.1

## The velocity you control, like [member CharacterBody2D.velocity]. Updated every
## physics step with what really happened (blocked by a wall, hit by a crate...)
## before your [method Node._physics_process] runs.
var velocity: Vector2 = Vector2.ZERO

var _on_floor := false
var _on_wall := false
var _on_ceiling := false
var _floor_normal := Vector2.UP
var _wall_normal := Vector2.ZERO
var _platform_velocity := Vector2.ZERO
var _floor_collider: Object = null
var _floor_rid := RID()
var _floor_point := Vector2.ZERO
var _floor_shape := -1
var _snap_distance := 0.0

var _sensed_velocity := Vector2.ZERO
var _sensed_linear := Vector2.ZERO # body velocity as last seen/set by this class
var _velocity_after_move := Vector2.ZERO # `velocity` as move_and_slide() left it
var _last_origin := Vector2.ZERO
var _time_on_floor := 0.0
var _time_since_floor := 0.0
var _left_on_purpose := false
var _was_on_wall := false
var _was_on_ceiling := false
var _ceiling_normal := Vector2.ZERO
var _wall_collider: Object = null
var _static_contacts: Array = [] # [[normal, point], ...] this step, non-rigid only
var _ghost_hit := false
var _last_ground_speed := 0.0
var _steep_from_contacts := false
var _steep_from_cast := false
var _steep_normal := Vector2.ZERO
var _applied_velocity := Vector2.ZERO
var _anchor_body: Object = null
var _anchor_offset := Vector2.ZERO
var _squeeze := 0.0
var _crush_timer := 0.0
var _crush_reported := false
var _last_steep_normal := Vector2.ZERO
var _floor_lock_timer := 0.0
var _drop_exceptions: Array = [] # [[rid, time_left], ...]
var _blocking_normals := PackedVector2Array()
var _blocking_gaps := PackedFloat32Array() # distance to each blocking surface (0 = touching)
var _blocking_rigid := PackedByteArray()   # 1 = the surface belongs to a rigid body
var _last_floor_rid := RID()
var _last_raw_platform_velocity := Vector2.ZERO

var _contact_floor_found := false
var _contact_floor_normal := Vector2.UP
var _contact_floor_collider: Object = null
var _contact_floor_rid := RID()
var _contact_floor_point := Vector2.ZERO
var _contact_floor_shape := -1
var _contact_floor_velocity := Vector2.ZERO

var _motion_params := PhysicsTestMotionParameters2D.new()
var _motion_result := PhysicsTestMotionResult2D.new()
var _step_params := PhysicsTestMotionParameters2D.new() # no recovery reporting: ignores overlap with the ledge


func _ready() -> void:
	lock_rotation = true
	custom_integrator = true
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = maxi(max_contacts_reported, 8)
	if continuous_cd == CCD_MODE_DISABLED:
		continuous_cd = CCD_MODE_CAST_SHAPE
	var mat: PhysicsMaterial
	if physics_material_override:
		mat = physics_material_override.duplicate()
	else:
		mat = PhysicsMaterial.new()
	mat.friction = 0.0
	# Absorbent with bounce 1 cancels the other body's bounce (a bouncy ball
	# must not launch the character), but bouncy pads still work in your code.
	mat.bounce = 1.0
	mat.absorbent = true
	physics_material_override = mat
	_motion_params.recovery_as_collision = true
	_motion_params.margin = _SAFE_MARGIN
	_step_params.margin = _SAFE_MARGIN
	_last_origin = global_position
	set_notify_transform(true) # to notice teleports (position set by code)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree() and not Engine.is_editor_hint():
		if global_position.distance_to(_last_origin) > 0.01: # not handled by move_and_slide() yet
			_on_teleported(global_position - _last_origin)


# ---------------------------------------------------------------- public API

## Moves the character with [member velocity]. Call it once per
## [method Node._physics_process], after changing [member velocity].
func move_and_slide() -> void:
	# Moved by code since the last step (respawn, portal...)? Handle it now:
	# Godot only passes a node's new position to the physics server later in
	# the frame, so the character would still act on the old spot.
	if global_position.distance_to(_last_origin) > 0.01:
		_on_teleported(global_position - _last_origin)
	var up := up_direction
	var right := Vector2(-up.y, up.x)
	var dt := get_physics_process_delta_time()
	var out: Vector2

	# Impulses or velocity changes from other scripts since the last step
	# (explosions, bumpers, apply_central_impulse...) are added, not overwritten.
	# Setting linear_velocity to zero (a respawn, a freeze) counts as a stop.
	var body_velocity := PhysicsServer2D.body_get_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY) as Vector2
	var external := body_velocity - _sensed_linear
	if external.length_squared() > 0.0001:
		# If the script changed `velocity` by about the same amount, it set both
		# properties (respawn, launch pad...): that is one change, not two.
		var own_change := velocity - _velocity_after_move
		if own_change.distance_to(external) < external.length() * 0.5:
			pass
		elif body_velocity.length_squared() < 0.0001:
			velocity = Vector2.ZERO
		else:
			velocity += external
		_sensed_linear = body_velocity

	_applied_velocity = Vector2.ZERO
	_last_ground_speed = 0.0
	if _on_floor and velocity.dot(up) > _MIN_SEPARATION_SPEED:
		# Leaving the floor on purpose (jump): keep the platform's momentum, and
		# push a rigid floor down (jumping off a crate, seesaw, ball...).
		var rb := _floor_collider as RigidBody2D if is_instance_valid(_floor_collider) else null
		if rb and apply_weight_to_floor and jump_push > 0.0 and not rb.freeze:
			_push_floor_on_jump(rb, velocity.dot(up), up)
		out = velocity + _platform_momentum(_platform_velocity, up)
		velocity = out
		_detach_from_floor(_LEAVE_FLOOR_LOCK)
		_predict_steep_contact(out, up, dt)
		out = _clip_blocking(out, right)
		out = _predict_landing(out, up, dt) # a low ceiling right above
	elif _on_floor:
		_steep_from_cast = false
		var xf := _get_xf()
		if _snap_distance > _SAFE_MARGIN:
			xf.origin -= up * (_snap_distance - _SAFE_MARGIN * 0.5)
			_set_xf(xf)
			_snap_distance = 0.0
		var n := _floor_normal
		var tangent := Vector2(-n.y, n.x) # points "right" along the surface
		var speed := velocity.dot(right)
		out = _platform_velocity + tangent * speed
		out += _hold_spot_on_character(tangent, speed, dt)
		if max_step_height > 0.0 and absf(speed) > 1.0 and _check_step(xf, speed, up, right, dt):
			# Continue at a moderate speed onto the ledge, speeds back up after.
			speed = signf(speed) * minf(absf(speed), _STEP_MAX_SPEED)
			velocity = right * speed
			out = _platform_velocity + right * speed
		else:
			out = _follow_slope_change(xf, out, n, speed, up, dt)
			out = _clip_blocking(out, right)
		# Only gravity's push into the surface: no sliding down slopes, and the
		# solver turns it into the character's weight on whatever is below.
		var press := maxf(get_gravity().dot(-n), 0.0) * dt
		if not _floor_collider is RigidBody2D:
			# static floors only need a token press: at low physics rates a full
			# step of gravity sinks past one-way platforms' 1 px margin
			press = minf(press, 0.5 / dt)
		elif not apply_weight_to_floor:
			press = minf(press, 1.0)
		_applied_velocity = out
		_last_ground_speed = speed
		out -= n * press
	else:
		_predict_steep_contact(velocity, up, dt)
		out = _slide_steep(velocity, up, right)
		out = _predict_landing(out, up, dt)

	if not _on_floor:
		_applied_velocity = out
	linear_velocity = out
	angular_velocity = 0.0
	_sensed_linear = out
	_velocity_after_move = velocity


func is_on_floor() -> bool:
	return _on_floor

func is_on_wall() -> bool:
	return _on_wall

func is_on_ceiling() -> bool:
	return _on_ceiling

func get_floor_normal() -> Vector2:
	return _floor_normal

## Floor angle in radians (0 = flat).
func get_floor_angle() -> float:
	return acos(clampf(_floor_normal.dot(up_direction), -1.0, 1.0))

func get_wall_normal() -> Vector2:
	return _wall_normal

## True while sliding down (or pressed against) a slope too steep to stand on.
## Handy for a slide animation, or to block a double jump while sliding.
func is_on_steep_slope() -> bool:
	return not _on_floor and (_steep_from_contacts or _steep_from_cast)

## The steep slope's normal while [method is_on_steep_slope], else Vector2.ZERO.
func get_steep_slope_normal() -> Vector2:
	return _steep_normal if is_on_steep_slope() else Vector2.ZERO

## How deep (px) the character is currently squeezed from opposite sides.
## 0 when free. Compare with [member crush_depth].
func get_squeeze_depth() -> float:
	return _squeeze

## Velocity of what it is standing on.
func get_platform_velocity() -> Vector2:
	return _platform_velocity

## The node it is standing on (StaticBody2D, RigidBody2D, TileMapLayer...), or null.
func get_floor_collider() -> Object:
	return _floor_collider if _on_floor else null

## If standing on a one-way platform, falls through it and returns true. The
## platform is ignored for at least [param duration] seconds, and until the
## character is fully out of it. Works with one-way
## CollisionShape2D / CollisionPolygon2D and TileMapLayer tiles.
func drop_through_one_way(duration: float = 0.25) -> bool:
	if not _on_floor or not _floor_rid.is_valid() \
			or not _is_one_way(_floor_collider, _floor_rid, _floor_shape):
		return false
	PhysicsServer2D.body_add_collision_exception(get_rid(), _floor_rid)
	_drop_exceptions.append([_floor_rid, duration])
	_detach_from_floor(duration)
	return true


## Lets go of the floor without needing an upward velocity: floor detection and
## snapping pause for [param duration] seconds. Use it for dashes off ledges,
## ladder or rope grabs, sideways knockback, or anything that must not stay
## glued to the ground. The platform's momentum follows [member platform_on_leave].
func leave_floor(duration: float = 0.1) -> void:
	if _on_floor:
		velocity += _platform_momentum(_platform_velocity, up_direction)
	_detach_from_floor(duration)


## Moves the character to [param target] (global), e.g. for respawns,
## checkpoints and portals. The velocity is reset unless [param keep_velocity].
## Setting [code]global_position[/code] directly works too. To launch it from
## the new spot, set [member velocity] afterwards.
func teleport(target: Vector2, keep_velocity: bool = false) -> void:
	if not keep_velocity:
		velocity = Vector2.ZERO
		linear_velocity = Vector2.ZERO
	global_position = target
	_on_teleported(target - _last_origin)
	_velocity_after_move = velocity


## Seconds since it last stood on the floor (0 while on the floor).
func get_time_since_floor() -> float:
	return 0.0 if _on_floor else _time_since_floor

## Seconds it has been standing on the floor (0 while in the air).
func get_time_on_floor() -> float:
	return _time_on_floor if _on_floor else 0.0

## Coyote time in one call: true while on the floor, or for [param grace] seconds
## after walking off a ledge. False after jumping, dropping through a platform or
## [method leave_floor], so it can't give a second jump.
## [codeblock]
## if Input.is_action_just_pressed("jump") and was_on_floor_recently(0.1):
##     velocity.y = -jump_velocity
## [/codeblock]
func was_on_floor_recently(grace: float = 0.1) -> bool:
	return _on_floor or (not _left_on_purpose and _time_since_floor <= grace)

## -1 if touching a wall on the left, 1 on the right, 0 if none. Uses the screen
## sides relative to [member up_direction]. Great for wall jumps:
## [code]velocity.x = -get_wall_direction() * wall_jump_speed[/code].
func get_wall_direction() -> int:
	if not _on_wall:
		return 0
	var side := _wall_normal.dot(Vector2(-up_direction.y, up_direction.x))
	return 0 if absf(side) < 0.01 else (-1 if side > 0.0 else 1)

## The wall it is touching (StaticBody2D, TileMapLayer...), or null.
func get_wall_collider() -> Object:
	return _wall_collider if _on_wall else null

## The ceiling's normal while [method is_on_ceiling], else Vector2.ZERO.
func get_ceiling_normal() -> Vector2:
	return _ceiling_normal if _on_ceiling else Vector2.ZERO

## Is there a wall within [param distance] px on that side ([param direction] -1
## = left, 1 = right)? Works even when not pushing into it, unlike
## [method is_on_wall]. Walkable slopes don't count. Use it for wall slides,
## wall jumps and "don't turn around into a wall" AI.
func test_wall(direction: int, distance: float = 2.0) -> bool:
	if direction == 0:
		return false
	var right := Vector2(-up_direction.y, up_direction.x)
	_step_params.from = _get_xf()
	_step_params.motion = right * signf(direction) * distance
	if not PhysicsServer2D.body_test_motion(get_rid(), _step_params, _motion_result):
		return false
	var n := _motion_result.get_collision_normal()
	var floor_cos := cos(floor_max_angle + 0.01)
	return n.dot(up_direction) < floor_cos and n.dot(up_direction) > -floor_cos

## Is there walkable ground ahead on that side ([param direction] -1 = left,
## 1 = right), [param distance] px past the character's edge, no more than
## [param max_drop] px below its feet? False at a ledge or a pit. The classic
## "don't walk off the edge" check for enemies, or for stopping at edges.
func is_floor_ahead(direction: int, distance: float = 8.0, max_drop: float = -1.0) -> bool:
	if direction == 0:
		return is_on_floor()
	if max_drop < 0.0:
		max_drop = maxf(floor_snap_length, max_step_height) + 2.0
	var up := up_direction
	var right := Vector2(-up.y, up.x)
	var extents := _shape_extents()
	var origin := _get_xf().origin
	var from := origin + right * signf(direction) * (extents.x + distance) + up * extents.y
	var to := origin + right * signf(direction) * (extents.x + distance) - up * (extents.y + max_drop)
	var query := PhysicsRayQueryParameters2D.create(from, to, collision_mask, [get_rid()])
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and (hit.normal as Vector2).dot(up) >= cos(floor_max_angle + 0.01)

## True if the character could move by [param offset] without hitting anything.
## For crouching: before standing back up, check
## [code]can_move_by(up_direction * height_difference)[/code]. Also handy for
## ledge climbs and teleports.
func can_move_by(offset: Vector2) -> bool:
	return not test_move(_get_xf(), offset)


# ---------------------------------------------------------------- sensing
# Runs every physics step before _physics_process: finds floor/walls/ceiling and
# refreshes `velocity` with what really happened during the last step.

func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	var up := up_direction
	var right := Vector2(-up.y, up.x)
	_tick_timers(state.step)

	var real := state.linear_velocity
	var was_on_floor := _on_floor
	var prev_platform_velocity := _platform_velocity
	_scan_contacts(state, up)
	_detect_crush(state)
	_ghost_hit = was_on_floor and _hit_ghost_edge(up, right)
	_detect_floor(state, real, up, was_on_floor, prev_platform_velocity)

	if _on_floor:
		_time_on_floor = _time_on_floor + state.step if was_on_floor else 0.0
		_time_since_floor = 0.0
		_left_on_purpose = false
		var rel := real - _platform_velocity
		var tangent := Vector2(-_floor_normal.y, _floor_normal.x)
		# On the floor, velocity.x is the speed along the ground.
		var speed := rel.dot(tangent) if was_on_floor else rel.dot(right)
		if _ghost_hit:
			speed = _last_ground_speed # the bump wasn't real: keep going
		velocity = right * speed
		if not was_on_floor:
			landed.emit.call_deferred(maxf(-real.dot(up), 0.0))
	else:
		_time_since_floor += state.step
		_snap_distance = 0.0
		velocity = real
		if was_on_floor:
			# walked off: the body still moves with the platform, so take back
			# what platform_on_leave says not to keep
			velocity += _platform_momentum(prev_platform_velocity, up) - prev_platform_velocity
			left_floor.emit.call_deferred()
		_platform_velocity = Vector2.ZERO
	_sensed_velocity = velocity
	_sensed_linear = state.linear_velocity
	_last_origin = state.transform.origin

	if _on_wall and not _was_on_wall:
		hit_wall.emit.call_deferred(_wall_normal)
	if _on_ceiling and not _was_on_ceiling:
		hit_ceiling.emit.call_deferred(_ceiling_normal)
	_was_on_wall = _on_wall
	_was_on_ceiling = _on_ceiling


func _tick_timers(dt: float) -> void:
	_floor_lock_timer = maxf(_floor_lock_timer - dt, 0.0)
	var i := _drop_exceptions.size() - 1
	while i >= 0:
		_drop_exceptions[i][1] -= dt
		if _drop_exceptions[i][1] <= 0.0:
			var rid: RID = _drop_exceptions[i][0]
			if rid.is_valid():
				PhysicsServer2D.body_remove_collision_exception(get_rid(), rid)
				if _overlaps(rid):
					# still inside the platform: keep ignoring it a bit longer
					PhysicsServer2D.body_add_collision_exception(get_rid(), rid)
					_drop_exceptions[i][1] = 0.05
					i -= 1
					continue
			_drop_exceptions.remove_at(i)
		i -= 1


## True if any of our shapes overlaps the body [param rid] (one-way or not).
func _overlaps(rid: RID) -> bool:
	var space := get_world_2d().direct_space_state
	var xf := _get_xf()
	var query := PhysicsShapeQueryParameters2D.new()
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	for i in PhysicsServer2D.body_get_shape_count(get_rid()):
		query.shape_rid = PhysicsServer2D.body_get_shape(get_rid(), i)
		query.transform = xf * PhysicsServer2D.body_get_shape_transform(get_rid(), i)
		for hit in space.intersect_shape(query, 16):
			if hit.rid == rid:
				return true
	return false


## "Ghost collisions": where a polygon is split into convex pieces (or tiles
## meet), the ground has hidden corners. Running along it, the shape can catch
## one and get stopped and bounced. A contact facing against the movement is a
## ghost when the ground continues smoothly on both sides of it; a real ledge
## has a drop or a rise on one side.
func _hit_ghost_edge(up: Vector2, right: Vector2) -> bool:
	if absf(_last_ground_speed) < 1.0 or _static_contacts.is_empty():
		return false
	var dir := right * signf(_last_ground_speed)
	var tolerance := 3.0 * tan(floor_max_angle) + 1.0
	var found := false
	for c in _static_contacts:
		var n: Vector2 = c[0]
		var point: Vector2 = c[1]
		if n.dot(dir) > -0.2:
			continue # not against the movement
		if _ground_height_near(point + dir * 3.0, point, up, tolerance) \
				and _ground_height_near(point - dir * 3.0, point, up, tolerance):
			found = true
			# forget it as a wall too
			var i := _blocking_normals.find(n)
			if i >= 0:
				_blocking_normals.remove_at(i)
				_blocking_gaps.remove_at(i)
				_blocking_rigid.remove_at(i)
	if found and _blocking_normals.is_empty():
		_on_wall = false
	return found


## Is there walkable ground at about the height of [param ref] around [param at]?
func _ground_height_near(at: Vector2, ref: Vector2, up: Vector2, tolerance: float) -> bool:
	var from := at + up * (tolerance + 1.0)
	var query := PhysicsRayQueryParameters2D.create(from, at - up * (tolerance + 1.0), collision_mask, [get_rid()])
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or (hit.normal as Vector2).dot(up) < cos(floor_max_angle + 0.01):
		return false
	return absf((hit.position - ref).dot(up)) <= tolerance


func _detect_crush(state: PhysicsDirectBodyState2D) -> void:
	var count := state.get_contact_count()
	var deepest := 0.0
	var crusher: Object = null
	var heavy: Object = null
	for i in count:
		var ni := state.get_contact_local_normal(i)
		var di := (state.get_contact_collider_position(i) - state.get_contact_local_position(i)).dot(ni)
		var oi := state.get_contact_collider_object(i)
		for j in range(i + 1, count):
			var nj := state.get_contact_local_normal(j)
			if ni.dot(nj) > -0.7:
				continue # not opposite sides
			var dj := (state.get_contact_collider_position(j) - state.get_contact_local_position(j)).dot(nj)
			var oj := state.get_contact_collider_object(j)
			if di + dj > deepest:
				deepest = di + dj
				# blame the one that moves (platform, falling crate) if there is one
				crusher = oj if (oi is StaticBody2D and not oi is AnimatableBody2D) else oi
			if crush_by_weight:
				for o in [oi, oj]:
					if o is RigidBody2D and (o as RigidBody2D).mass >= mass * crush_mass_ratio:
						heavy = o
	_squeeze = maxf(deepest, 0.0)
	if heavy:
		crusher = heavy
	if (crush_by_depth and _squeeze > crush_depth) or heavy != null:
		_crush_timer += state.step
		if _crush_timer >= crush_time and not _crush_reported:
			_crush_reported = true
			crushed.emit.call_deferred(crusher)
	elif not crush_by_depth or _squeeze < crush_depth * 0.5:
		_crush_timer = 0.0
		_crush_reported = false
	else:
		_crush_timer = 0.0


func _scan_contacts(state: PhysicsDirectBodyState2D, up: Vector2) -> void:
	_on_wall = false
	_on_ceiling = false
	_wall_normal = Vector2.ZERO
	_blocking_normals.clear()
	_blocking_gaps.clear()
	_blocking_rigid.clear()
	_steep_from_contacts = false
	_contact_floor_found = false
	var best_floor_dot := -2.0
	var floor_cos := cos(floor_max_angle + 0.01)
	_static_contacts.clear()
	for i in state.get_contact_count():
		var n := state.get_contact_local_normal(i)
		var d := n.dot(up)
		var obj := state.get_contact_collider_object(i)
		if not (obj is RigidBody2D):
			_static_contacts.append([n, state.get_contact_local_position(i)])
		if d >= floor_cos:
			if d > best_floor_dot:
				best_floor_dot = d
				_contact_floor_found = true
				_contact_floor_normal = n
				_contact_floor_collider = obj
				_contact_floor_rid = state.get_contact_collider(i)
				_contact_floor_point = state.get_contact_collider_position(i)
				_contact_floor_shape = state.get_contact_collider_shape(i)
				_contact_floor_velocity = state.get_contact_collider_velocity_at_position(i)
		elif d <= -floor_cos:
			_on_ceiling = true
			_ceiling_normal = n
		else:
			_on_wall = true
			_wall_normal = n
			_wall_collider = obj
			# Static walls / too-steep slopes block horizontal movement so the
			# solver can't push us up them. Rigid bodies stay pushable from the
			# side, but not when we're up on their slope (side of a ball).
			var rigid := obj is RigidBody2D
			if not rigid or d > _RIGID_CLIMB_DOT:
				_blocking_normals.push_back(n)
				_blocking_gaps.push_back(0.0)
				_blocking_rigid.push_back(1 if rigid else 0)
				if not rigid and n.dot(up) > 0.05:
					_last_steep_normal = n
					_steep_from_contacts = true
					_steep_normal = n


func _detect_floor(state: PhysicsDirectBodyState2D, vel: Vector2, up: Vector2,
		was_on_floor: bool, prev_platform_velocity: Vector2) -> void:
	_on_floor = false
	_snap_distance = 0.0
	if _floor_lock_timer > 0.0:
		return
	var floor_cos := cos(floor_max_angle + 0.01)
	var prev_normal := _floor_normal
	var probe_len := _GROUND_PROBE_LENGTH
	if was_on_floor:
		probe_len = maxf(floor_snap_length, _GROUND_PROBE_LENGTH)

	# 1) Cast the body's own shape downwards.
	_motion_params.from = state.transform
	_motion_params.motion = -up * probe_len
	var probe_hit := false
	if PhysicsServer2D.body_test_motion(get_rid(), _motion_params, _motion_result):
		var n := _motion_result.get_collision_normal()
		var sunk := _motion_result.get_travel().dot(up)
		if sunk > _SAFE_MARGIN * 2.0 and n.dot(up) > 0.0:
			# A fast landing can sink a few px into the ground. Lift the body out
			# now (left to the solver, the push-out looks like bouncing off), then
			# measure the floor again from there: the normal reported while sunk
			# in is unreliable at polygon corners and tile seams.
			var lifted := state.transform
			lifted.origin += up * (sunk - _SAFE_MARGIN)
			state.transform = lifted
			_step_params.from = lifted
			_step_params.motion = -up * (probe_len + _SAFE_MARGIN * 2.0)
			if PhysicsServer2D.body_test_motion(get_rid(), _step_params, _motion_result):
				n = _motion_result.get_collision_normal()
		if n.dot(up) < floor_cos and n.dot(up) > -floor_cos:
			# Pressed against a wall, a steep slope or the corner of a crate being
			# pushed, going down touches that first and hides the floor right
			# below. Look again past it: without that body for a moving one,
			# 1 px away from it for level geometry (often the same body as the floor).
			_step_params.from = state.transform
			_step_params.motion = -up * probe_len
			var skipped: Array[RID] = []
			for attempt in 3: # a stack of crates being pushed can take a few
				if _motion_result.get_collider() is RigidBody2D:
					skipped.append(_motion_result.get_collider_rid())
					_step_params.exclude_bodies = skipped
				elif attempt == 0:
					var right := Vector2(-up.y, up.x)
					_step_params.from.origin += right * signf(n.dot(right)) * 1.0
				else:
					break
				if not PhysicsServer2D.body_test_motion(get_rid(), _step_params, _motion_result):
					break
				n = _motion_result.get_collision_normal()
				if n.dot(up) >= floor_cos or n.dot(up) <= -floor_cos:
					break
			_step_params.exclude_bodies = []
		if n.dot(up) >= floor_cos:
			probe_hit = true
			_floor_normal = n
			_floor_collider = _motion_result.get_collider()
			_floor_rid = _motion_result.get_collider_rid()
			_floor_point = _motion_result.get_collision_point()
			_floor_shape = _motion_result.get_collider_shape()
			_platform_velocity = _motion_result.get_collider_velocity()

	# 2) Fall back to the contacts the solver reported.
	if not probe_hit:
		if not _contact_floor_found:
			return
		_floor_normal = _contact_floor_normal
		_floor_collider = _contact_floor_collider
		_floor_rid = _contact_floor_rid
		_floor_point = _contact_floor_point
		_floor_shape = _contact_floor_shape
		_platform_velocity = _contact_floor_velocity

	if is_instance_valid(_floor_collider) and _floor_collider is RigidBody2D:
		# Rigid floors: follow their movement, plus rotation only where it moves
		# the surface up/down (a tilting seesaw). The spin sliding along the
		# surface (a rolling ball) must not drag the character along.
		var rb := _floor_collider as RigidBody2D
		if rb is RigidCharacter2D:
			# another character: its real movement, without its floor press
			_platform_velocity = (rb as RigidCharacter2D)._applied_velocity
		else:
			var offset := _floor_point - rb.global_position
			var spin := Vector2(-offset.y, offset.x) * rb.angular_velocity
			_platform_velocity = rb.linear_velocity + _floor_normal * spin.dot(_floor_normal)
	elif _floor_rid == _last_floor_rid and was_on_floor:
		# Kinematic platforms (AnimatableBody2D...) report last step's velocity
		# and get their next one later this frame. Predict it from the change
		# since last step, so riders don't lag behind when it speeds up, slows
		# down or turns around.
		var raw := _platform_velocity
		var accel := raw - _last_raw_platform_velocity
		_last_raw_platform_velocity = raw
		_platform_velocity = raw + accel.limit_length(raw.length() * 0.5 + 50.0)
	else:
		_last_raw_platform_velocity = _platform_velocity
	_last_floor_rid = _floor_rid
	if not ride_platforms:
		_platform_velocity = Vector2.ZERO

	# 3) A steep-ish "floor" can be a corner the rounded shape is hanging on
	#    (top edge of a wall). Only accept it if the ground right below the
	#    body is walkable too, else jumps could hop up walls via their edges.
	if _floor_normal.dot(up) < cos(minf(_CORNER_CHECK_ANGLE, floor_max_angle)) \
			and not _ground_below_is_walkable(state.transform.origin, up, _floor_collider is RigidBody2D):
		_floor_normal = prev_normal
		return

	# 4) Moving away from that surface (launched, bounced, knocked up)? Then we
	#    are not on it. When already grounded, the solver can deflect us a bit at
	#    seams between segments, so it must look like separation from both the
	#    previous and the new surface.
	#    Already standing, a small kick from the solver (polygon corners, seams)
	#    isn't leaving: only a real one is. Jumps and impulses from code are
	#    handled in move_and_slide() at the normal threshold.
	var rel := vel - (prev_platform_velocity if was_on_floor else _platform_velocity)
	var threshold := _GROUNDED_SEPARATION_SPEED if was_on_floor else _MIN_SEPARATION_SPEED
	var away_new := rel.dot(_floor_normal) > threshold
	var away_prev := rel.dot(prev_normal) > threshold
	if away_new and (away_prev or not was_on_floor) and not _ghost_hit:
		_floor_normal = prev_normal
		return

	_on_floor = true
	# 5) Remember how far the ground is, move_and_slide() snaps down to it.
	if probe_hit and was_on_floor:
		_snap_distance = maxf(-_motion_result.get_travel().dot(up), 0.0)


## Ray straight down from the body. For moving (rigid) floors the ray must hit
## that same body: standing on the side of a ball or a tumbling crate isn't
## standing on it.
func _ground_below_is_walkable(origin: Vector2, up: Vector2, must_be_floor_body: bool) -> bool:
	var depth := maxf((origin - _floor_point).dot(up), 0.0) * 2.0 + floor_snap_length + 4.0
	var query := PhysicsRayQueryParameters2D.create(origin, origin - up * depth, collision_mask, [get_rid()])
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or (hit.normal as Vector2).dot(up) < cos(floor_max_angle + 0.01):
		return false
	return not must_be_floor_body or hit.rid == _floor_rid


# ---------------------------------------------------------------- moving helpers

func _get_xf() -> Transform2D:
	return PhysicsServer2D.body_get_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM)


func _set_xf(xf: Transform2D) -> void:
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, xf)
	_last_origin = xf.origin


## Stops movement into static walls and too-steep slopes. It may still close
## the gap to a surface found ahead, so it ends up touching it, not hovering.
## The excess is taken off sideways so it can't turn into climbing.
func _clip_blocking(vel: Vector2, right: Vector2) -> Vector2:
	var dt := get_physics_process_delta_time()
	for i in _blocking_normals.size():
		var n := _blocking_normals[i]
		var side := n.dot(right)
		if absf(side) < 0.01:
			continue
		var out_dir := right * signf(side)
		var approach := -vel.dot(n)
		var allowed := _blocking_gaps[i] / dt
		if approach > allowed:
			vel += out_dir * ((approach - allowed) / absf(side))
	return vel


## Called when code moves the body (global_position / position / teleport()).
## Forgets floor, platform and snapping state from the old place, and sets the
## position once more: with continuous collision detection on, Godot otherwise
## sweeps the body along the whole path from the old place on the next step and
## can shove it out of position at the new one (a respawn popping up 50 px).
## Setting it a second time makes the old place forgotten.
func _on_teleported(_offset: Vector2) -> void:
	var xf := global_transform
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, xf)
	_last_origin = xf.origin
	# whatever velocity was set together with the move is the new starting point
	_sensed_linear = PhysicsServer2D.body_get_state(get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY)
	_on_floor = false
	_on_wall = false
	_on_ceiling = false
	_snap_distance = 0.0
	_platform_velocity = Vector2.ZERO
	_anchor_body = null
	_last_steep_normal = Vector2.ZERO
	_blocking_normals.clear()
	_blocking_gaps.clear()
	_blocking_rigid.clear()
	_static_contacts.clear()


## Jumping off a rigid body pushes it down. The push is sized by the body's
## effective mass at the jump spot (a seesaw's tip is much lighter than the
## whole plank), so the spot never gets kicked faster than jump_push times the
## jump speed, and by the character's mass when that is lighter.
func _push_floor_on_jump(rb: RigidBody2D, jump_speed: float, up: Vector2) -> void:
	var offset := _floor_point - rb.global_position
	var effective_mass := rb.mass
	var state := PhysicsServer2D.body_get_direct_state(rb.get_rid())
	if state:
		var r := offset - state.center_of_mass
		var arm := r.x * -up.y - r.y * -up.x # how much of the push turns the body
		var inverse := state.inverse_mass + state.inverse_inertia * arm * arm
		if inverse > 0.0:
			effective_mass = 1.0 / inverse
	rb.apply_impulse(-up * jump_speed * jump_push * minf(mass, effective_mass), offset)


func _detach_from_floor(lock_time: float) -> void:
	var was := _on_floor
	_on_floor = false
	_left_on_purpose = true
	_time_since_floor = 0.0
	_floor_lock_timer = maxf(_floor_lock_timer, lock_time)
	_platform_velocity = Vector2.ZERO
	_snap_distance = 0.0
	if was:
		left_floor.emit()


## The part of a platform's velocity the character keeps when leaving it.
func _platform_momentum(platform_velocity: Vector2, up: Vector2) -> Vector2:
	match platform_on_leave:
		PlatformOnLeave.ADD_UPWARD_VELOCITY:
			return up * maxf(platform_velocity.dot(up), 0.0)
		PlatformOnLeave.DO_NOTHING:
			return Vector2.ZERO
	return platform_velocity


## Half width and half height of the collision shapes (relative to up_direction).
func _shape_extents() -> Vector2:
	var rect := Rect2()
	var first := true
	for owner_id in get_shape_owners():
		if is_shape_owner_disabled(owner_id):
			continue
		var owner_xf := shape_owner_get_transform(owner_id)
		for i in shape_owner_get_shape_count(owner_id):
			var r := owner_xf * shape_owner_get_shape(owner_id, i).get_rect()
			rect = r if first else rect.merge(r)
			first = false
	if first:
		return Vector2(8, 8)
	# distance from the body's origin to the furthest edge, in each direction
	var half := Vector2(maxf(absf(rect.position.x), absf(rect.end.x)), maxf(absf(rect.position.y), absf(rect.end.y)))
	var right := Vector2(-up_direction.y, up_direction.x)
	return Vector2(absf(half.x * right.x) + absf(half.y * right.y), absf(half.x * up_direction.x) + absf(half.y * up_direction.y))


## Shape cast from [param from] by [param motion] into _motion_result that looks
## past rigid bodies (up to 3, never the one it stands on): they must really be
## touched to get pushed or hit, but a crate in the way must not hide the wall or
## floor right behind it.
func _cast_past_rigid(from: Transform2D, motion: Vector2) -> bool:
	_step_params.from = from
	_step_params.motion = motion
	var hit := PhysicsServer2D.body_test_motion(get_rid(), _step_params, _motion_result)
	if not hit or not _motion_result.get_collider() is RigidBody2D:
		return hit
	var skipped: Array[RID] = []
	while hit and _motion_result.get_collider() is RigidBody2D and skipped.size() < 3:
		if _on_floor and _motion_result.get_collider() == _floor_collider:
			break # never look through what it stands on (a seesaw plank, a crate)
		skipped.append(_motion_result.get_collider_rid())
		_step_params.exclude_bodies = skipped
		hit = PhysicsServer2D.body_test_motion(get_rid(), _step_params, _motion_result)
	_step_params.exclude_bodies = []
	return hit and not _motion_result.get_collider() is RigidBody2D


## Running into a differently sloped floor this step (flat ground meeting an
## uphill slope, a downhill slope meeting flat ground): follow the new slope
## now instead of overshooting into it, which matters at low physics rates
## where one step can cover 10+ px. Running into a wall or a too-steep slope:
## stop right at it (it is added to the blocking surfaces for _clip_blocking),
## otherwise at high speed the body ends up deep inside and gets thrown out.
func _follow_slope_change(xf: Transform2D, out: Vector2, n: Vector2, speed: float, up: Vector2, dt: float) -> Vector2:
	var own := out - _platform_velocity
	if own.length() * dt < 0.5:
		return out
	if not _cast_past_rigid(xf, own * dt):
		return out
	var n2 := _motion_result.get_collision_normal()
	var floor_cos := cos(floor_max_angle + 0.01)
	if n2.dot(up) < floor_cos:
		if n2.dot(up) > -floor_cos: # wall or steep slope (not a ceiling)
			_blocking_normals.push_back(n2)
			_blocking_gaps.push_back(_motion_result.get_travel().dot(-n2) + 0.3) # end in light contact: keeps is_on_wall() and hit_wall working
			_blocking_rigid.push_back(0)
		return out
	if n2.dot(n) > 0.9999:
		return out
	# along the current floor up to the corner, the rest of the step along the new one
	var travel := _motion_result.get_travel()
	var remaining := maxf(dt - travel.length() / own.length(), 0.0)
	return _platform_velocity + (travel + Vector2(-n2.y, n2.x) * speed * remaining) / dt


## Standing still on another character's (round) head: hold the spot instead of
## slowly sliding off its curve while it moves.
func _hold_spot_on_character(tangent: Vector2, speed: float, dt: float) -> Vector2:
	var carrier := _floor_collider as RigidCharacter2D if is_instance_valid(_floor_collider) else null
	if carrier == null or absf(speed) > 1.0:
		_anchor_body = null
		return Vector2.ZERO
	if _anchor_body != carrier:
		_anchor_body = carrier
		_anchor_offset = global_position - carrier.global_position
		return Vector2.ZERO
	var error := carrier.global_position + _anchor_offset - global_position
	return tangent * clampf(error.dot(tangent) * 0.5 / dt, -300.0, 300.0)


## Contacts only show up after touching. Hitting a steep slope fast, the body
## would touch / not touch on alternate frames and the physics would turn the
## sideways speed into climbing. Cast ahead so it starts sliding right away.
func _predict_steep_contact(vel: Vector2, up: Vector2, dt: float) -> void:
	_steep_from_cast = false
	var xf := _get_xf()
	var found := false
	# 1) along the movement
	if vel.length_squared() > 1.0:
		found = _cast_for_steep(xf, vel * dt * 2.0 + vel.normalized() * 2.0, up)
	# 2) toward the steep slope touched recently (keeps sliding steady at the
	#    top of a jump, when the speed is near zero)
	if not found and _last_steep_normal != Vector2.ZERO:
		found = _cast_for_steep(xf, -_last_steep_normal * 3.0, up)
	if not found:
		_last_steep_normal = Vector2.ZERO


func _cast_for_steep(xf: Transform2D, motion: Vector2, up: Vector2) -> bool:
	# only level geometry: rigid bodies must really be touched to get pushed
	if not _cast_past_rigid(xf, motion):
		return false
	var n := _motion_result.get_collision_normal()
	var floor_cos := cos(floor_max_angle + 0.01)
	if n.dot(up) >= floor_cos or n.dot(up) <= -floor_cos:
		return false
	_blocking_normals.push_back(n)
	var gap := maxf(_motion_result.get_travel().dot(-n) - _SAFE_MARGIN, 0.0)
	_blocking_gaps.push_back(gap)
	_blocking_rigid.push_back(0)
	if gap < 1.0:
		_on_wall = true
	_wall_normal = n
	if n.dot(up) > 0.05:
		_last_steep_normal = n
		if gap < 1.5:
			_steep_from_cast = true
			_steep_normal = n
	return true


## Falling fast, the engine can let the body sink several px into the ground
## before it notices, then shove it out (a small bounce). Look ahead and arrive
## exactly on the ground instead (or in light contact with a ceiling when going
## up). Rigid bodies are looked past: hitting one keeps its full impact.
func _predict_landing(out: Vector2, up: Vector2, dt: float) -> Vector2:
	if out.length_squared() < 1.0:
		return out
	var xf := _get_xf()
	# two steps ahead: a platform moving toward the character closes the gap too
	if not _cast_past_rigid(xf, out * dt * 2.0):
		return out
	var n := _motion_result.get_collision_normal()
	var floor_cos := cos(floor_max_angle + 0.01)
	# relative to the surface: moving platforms (elevators...) report their velocity
	var surface_velocity := _motion_result.get_collider_velocity()
	var approach := -(out - surface_velocity).dot(n)
	if n.dot(up) <= -floor_cos:
		# Going into a ceiling (or one coming down): arrive in light contact, so
		# is_on_ceiling() and hit_ceiling still work, instead of sinking into it.
		var ceiling_allowed := (_motion_result.get_travel().dot(-n) + 0.3) / dt
		if approach > ceiling_allowed and out.dot(up) > 0.0:
			out -= up * minf((approach - ceiling_allowed) / -n.dot(up), out.dot(up))
		return out
	if n.dot(up) < floor_cos:
		return out
	var allowed := maxf(_motion_result.get_travel().dot(-n) - _SAFE_MARGIN, 0.0) / dt
	if approach > allowed:
		out += up * ((approach - allowed) / n.dot(up))
		# Landing in a corner (floor meeting a wall or steep slope): the floor
		# was hit first and hid the wall. Check the new motion against it too.
		if _cast_past_rigid(xf, out * dt):
			var n2 := _motion_result.get_collision_normal()
			var right := Vector2(-up.y, up.x)
			if n2.dot(up) < floor_cos and n2.dot(up) > -floor_cos and absf(n2.dot(right)) > 0.01:
				var wall_allowed := (_motion_result.get_travel().dot(-n2) + 0.3) / dt
				var wall_approach := -out.dot(n2)
				if wall_approach > wall_allowed:
					out += right * signf(n2.dot(right)) * ((wall_approach - wall_allowed) / absf(n2.dot(right)))
	return out


## In the air against a too-steep slope: slide down it like on ice. Input can
## push away from the slope but can't hold the character up on it or climb it.
func _slide_steep(vel: Vector2, up: Vector2, right: Vector2) -> Vector2:
	# the vertical change your code made this step is its gravity
	var own_gravity := up * (vel - _sensed_velocity).dot(up)
	vel = _clip_blocking(vel, right)
	for i in _blocking_normals.size():
		var n := _blocking_normals[i]
		if n.dot(up) < 0.05 or _blocking_rigid[i] == 1:
			continue # vertical walls, overhangs, moving bodies: nothing to slide on
		var downhill := Vector2(-n.y, n.x)
		if downhill.dot(up) > 0.0:
			downhill = -downhill
		var free_slide := _sensed_velocity.dot(downhill) + own_gravity.dot(downhill)
		var slide := vel.dot(downhill)
		if slide < free_slide:
			vel += downhill * (free_slide - slide)
	return vel


## Finds a ledge blocking the way (already touching it, or about to hit it this
## step) and tries to step onto it.
func _check_step(xf: Transform2D, speed: float, up: Vector2, right: Vector2, dt: float) -> bool:
	var dir := right * signf(speed)
	for n in _blocking_normals:
		if n.dot(dir) < -0.3:
			return _try_step_up(xf, up, dir, 0.0)
	# Look ahead one step: hitting a ledge corner at full speed makes the solver
	# bounce the body up, so step before the impact.
	_step_params.from = xf
	_step_params.motion = dir * (absf(speed) * dt + 1.0)
	if PhysicsServer2D.body_test_motion(get_rid(), _step_params, _motion_result):
		var n := _motion_result.get_collision_normal()
		if n.dot(up) < cos(floor_max_angle + 0.01) and n.dot(dir) < -0.3 \
				and not (_motion_result.get_collider() is RigidBody2D):
			return _try_step_up(xf, up, dir, _motion_result.get_travel().length())
	return false


## Moves the body up onto a small ledge in front of it.
func _try_step_up(xf: Transform2D, up: Vector2, dir: Vector2, extra_forward: float) -> bool:
	# 0) back off a little: at speed the body is often a few px inside the ledge
	xf.origin -= dir * _STEP_BACKOFF
	# 1) up (stop early under a low ceiling)
	_step_params.from = xf
	_step_params.motion = up * max_step_height
	var lift := up * max_step_height
	if PhysicsServer2D.body_test_motion(get_rid(), _step_params, _motion_result):
		lift = _motion_result.get_travel()
	if lift.dot(up) < 1.0:
		return false
	xf.origin += lift
	# 2) forward far enough to stand on the ledge: must be free, else it's a wall
	var forward := dir * (_STEP_FORWARD + _STEP_BACKOFF + extra_forward)
	_step_params.from = xf
	_step_params.motion = forward
	if PhysicsServer2D.body_test_motion(get_rid(), _step_params, _motion_result):
		return false
	xf.origin += forward
	# 3) down onto the ledge: must land on walkable ground, higher than before
	_step_params.from = xf
	_step_params.motion = -lift
	if not PhysicsServer2D.body_test_motion(get_rid(), _step_params, _motion_result):
		return false
	if _motion_result.get_collision_normal().dot(up) < cos(floor_max_angle + 0.01):
		return false
	var landing := _motion_result.get_travel()
	if (lift + landing).dot(up) < 0.5:
		return false
	xf.origin += landing
	_set_xf(xf)
	return true


func _is_one_way(collider: Object, rid: RID, shape: int) -> bool:
	if not is_instance_valid(collider) or shape < 0:
		return false
	if collider is CollisionObject2D:
		var co := collider as CollisionObject2D
		var owner_id := co.shape_find_owner(shape)
		return owner_id >= 0 and co.is_shape_owner_one_way_collision_enabled(owner_id)
	if collider is TileMapLayer:
		var layer := collider as TileMapLayer
		if layer.tile_set == null:
			return false
		var data := layer.get_cell_tile_data(layer.get_coords_for_body_rid(rid))
		if data == null:
			return false
		for pl in layer.tile_set.get_physics_layers_count():
			for p in data.get_collision_polygons_count(pl):
				if data.is_collision_polygon_one_way(pl, p):
					return true
	return false
