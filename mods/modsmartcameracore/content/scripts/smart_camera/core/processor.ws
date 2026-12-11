/**
 * The SmartCamera processor is a statemachine holding the heavy camera
 * computations, decoupled from the camera ticks.
 *
 * Each state runs a loop iterated once per frame thanks to SleepOneFrame, and
 * writes the desired camera values into the player's smart_camera_data. The
 * OnGameCameraTick event then only reads those values to move and transition
 * the camera, and writes back the current camera position and rotation so the
 * states can adjust their calculations based on them.
 */
statemachine class SC_processor {
  var player: CR4Player;
  var last_frame_time: float;

  function init(newPlayer: CR4Player) {
    player = newPlayer;
    this.GoToState('SC_Default');
  }

  function pickState(): name {
    if (
      !player.smart_camera_data.settings.is_enabled_in_combat &&
      !player.smart_camera_data.settings.is_enabled_in_exploration
    ) {
      return 'SC_Default';
    }

    if (player.IsInCombat()) {
      return 'SC_Combat';
    }

    return 'SC_Exploration';
  }

  function frameDelta(): float {
    var delta: float;
    var now: float;

    now = EngineTimeToFloat(theGame.GetEngineTime());
    delta = now - last_frame_time;
    last_frame_time = now;

    if (delta < 0 || delta > 0.1) {
      delta = 0.016;
    }

    return delta;
  }

  /**
   * Applies the desired camera values written by the active state's loop to
   * the camera's movement data. Only the O(1) lerp and damping calls are done
   * here, all the heavy computations live in the states.
   */
  function applyCamera(
    out moveData: SCameraMovementData,
    delta: float
  ) {
    var camera: CCustomCamera;
    var data: SC_data;

    data = player.smart_camera_data;

    if (data.processor_configure_camera) {
      camera = theGame.GetGameCamera();
      camera.ChangePivotDistanceController('Default');
      camera.ChangePivotRotationController('Exploration');
      camera.fov = data.settings.camera_fov;
      moveData.pivotRotationController = camera.GetActivePivotRotationController();
      moveData.pivotDistanceController = camera.GetActivePivotDistanceController();
      moveData.pivotPositionController = camera.GetActivePivotPositionController();
    }

    moveData.pivotPositionController.SetDesiredPosition(
      data.processor_desired_position
    );
    moveData.pivotDistanceController.SetDesiredDistance(
      data.processor_desired_distance
    );

    if (data.processor_set_desired_heading) {
      if (data.processor_yaw_strength > 0) {
        moveData.pivotRotationValue.Yaw = LerpAngleF(
          delta * data.processor_yaw_strength,
          moveData.pivotRotationValue.Yaw,
          data.processor_desired_yaw
        );
      }

      moveData.pivotRotationController.SetDesiredHeading(
        moveData.pivotRotationValue.Yaw
      );
    }

    if (data.processor_set_desired_pitch) {
      moveData.pivotRotationController.SetDesiredPitch(
        data.processor_desired_pitch_controller
      );
    }

    if (data.processor_pitch_strength > 0) {
      moveData.pivotRotationValue.Pitch = LerpAngleF(
        delta * data.processor_pitch_strength,
        moveData.pivotRotationValue.Pitch,
        data.processor_desired_pitch
      );
    }

    if (data.processor_roll_strength > 0) {
      moveData.pivotRotationValue.Roll = LerpAngleF(
        delta * data.processor_roll_strength,
        moveData.pivotRotationValue.Roll,
        data.processor_desired_roll
      );
    }

    DampVectorSpring(
      moveData.cameraLocalSpaceOffset,
      moveData.cameraLocalSpaceOffsetVel,
      data.processor_desired_offset,
      0.5f,
      delta * data.processor_offset_strength
    );
  }
}

state SC_Default in SC_processor {
  event OnEnterState(prevStateName: name) {
    player.smart_camera_data.processor_active_state = 'SC_Default';
    player.smart_camera_data.processor_camera_active = false;

    this.SC_Default_update();
  }

  latent function SC_Default_update() {
    var desired: name;

    while (true) {
      desired = parent.pickState();

      if (desired != 'SC_Default') {
        parent.GoToState(desired);
        return;
      }

      SleepOneFrame();
    }
  }
}

state SC_Combat in SC_processor {
  event OnEnterState(prevStateName: name) {
    player.smart_camera_data.processor_active_state = 'SC_Combat';

    this.SC_Combat_update();
  }

  latent function SC_Combat_update() {
    var delta: float;
    var is_mean_position_too_high: bool;
    var rotation: EulerAngles;
    var target_data: SC_CombatTargetData;

    while (true) {
      delta = parent.frameDelta();

      if (parent.pickState() != 'SC_Combat') {
        parent.GoToState(parent.pickState());
        return;
      }

      this.SC_Combat_beginFrame();
      this.SC_Combat_updateSmoothing(delta);
      this.SC_Combat_updateTargetData(delta, target_data, is_mean_position_too_high, rotation);
      this.SC_Combat_updateCursors(delta);
      this.SC_Combat_updateYaw(target_data, rotation);
      this.SC_Combat_updatePitch(rotation);
      this.SC_Combat_updateRoll(rotation);
      this.SC_Combat_updateOffset(target_data, is_mean_position_too_high);

      SleepOneFrame();
    }
  }

  function SC_Combat_beginFrame() {
    player.smart_camera_data.processor_camera_active = true;
    player.smart_camera_data.processor_configure_camera = true;
    player.smart_camera_data.processor_desired_position = player.GetWorldPosition();
    player.smart_camera_data.processor_desired_distance = 3.5f;
    player.smart_camera_data.processor_offset_strength =
      player.smart_camera_data.settings.overall_speed
      * 0.2
      * player.smart_camera_data.combat_start_smoothing;
    player.smart_camera_data.processor_set_desired_heading = false;
    player.smart_camera_data.processor_set_desired_pitch = false;
    player.smart_camera_data.processor_yaw_strength = 0;
    player.smart_camera_data.processor_pitch_strength = 0;
  }

  function SC_Combat_updateSmoothing(delta: float) {
    // 3 seconds
    player.smart_camera_data.combat_start_smoothing = LerpF(
      0.33 * delta,
      player.smart_camera_data.combat_start_smoothing,
      1
    );
  }

  function SC_Combat_updateTargetData(
    delta: float,
    out target_data: SC_CombatTargetData,
    out is_mean_position_too_high: bool,
    out rotation: EulerAngles
  ) {
    var player_position: Vector;

    player_position = player.GetWorldPosition();

    target_data = player.SC_computeCombatTargetData(
      player_position,
      delta
    );

    is_mean_position_too_high = target_data.mean_position.Z - player_position.Z > 3.5;

    if (target_data.should_lower_pitch) {
      // lower the position so the camera looks down
      target_data.mean_position.Z -= 1.5 * target_data.lower_pitch_amount;

      SC_updateCursor(
        delta,
        player.smart_camera_data.pitch_correction_cursor,
        true
      );
    }
    else if (
      player.smart_camera_data.combat_start_smoothing < 1 &&
      target_data.hostile_enemies_count > 0
    ) {
      target_data.mean_position.Z -= 1;

      SC_updateCursor(
        delta,
        player.smart_camera_data.pitch_correction_cursor,
        true
      );
    }
    else {
      SC_updateCursor(
        // the slighly slower decrease means the camera will always take a few
        // extra milliseconds to aim back at the mean_position before stopping
        // all corrections
        delta * 0.8,
        player.smart_camera_data.pitch_correction_cursor,
        false
      );
    }

    rotation = VecToRotation(
      target_data.mean_position - player.smart_camera_data.camera_position
    );
    rotation.Pitch *= -1;
  }

  function SC_Combat_updateCursors(delta: float) {
    player.smart_camera_data.desired_x_direction += theInput.GetActionValue(
      'GI_AxisRightX'
    )
      * delta
      * player.smart_camera_data.settings.horizontal_sensitivity;

    player.smart_camera_data.desired_x_direction = LerpF(
      delta * 0.3,
      player.smart_camera_data.desired_x_direction,
      0
    );

    player.smart_camera_data.camera_disable_cursor = SC_updateCursor(
      delta * 0.25,
      player.smart_camera_data.camera_disable_cursor,
      player.GetIsSprinting()
    );

    if (
      AbsF(
        player.smart_camera_data.desired_x_direction
      ) > 0.25
    ) {
      player.smart_camera_data.camera_disable_cursor = 1;
    }
  }

  function SC_Combat_updateYaw(
    target_data: SC_CombatTargetData,
    rotation: EulerAngles
  ) {
    if (player.smart_camera_data.camera_disable_cursor >= 0) {
      return;
    }

    player.smart_camera_data.processor_set_desired_heading = true;

    if (target_data.hostile_enemies_count > 0) {
      player.smart_camera_data.processor_desired_yaw = rotation.Yaw;
      player.smart_camera_data.processor_yaw_strength =
        player.smart_camera_data.settings.overall_speed
        * player.smart_camera_data.combat_start_smoothing
        * 2;
    }
    // that's for when you're in combat but there are no enemies targetting Geralt
    // or if the camera is disabled because the player is sprinting for a few
    // seconds
    else {
      player.smart_camera_data.processor_desired_yaw = player.GetHeading();
      player.smart_camera_data.processor_yaw_strength =
        player.smart_camera_data.settings.overall_speed
        * player.smart_camera_data.combat_start_smoothing;
    }
  }

  function SC_Combat_updatePitch(rotation: EulerAngles) {
    // some pitch correction if the mean position is too high compared to the
    // player, which means the target is probably off camera.
    if (thePlayer.IsCameraLockedToTarget()) {
      player.smart_camera_data.processor_set_desired_pitch = true;
      player.smart_camera_data.processor_desired_pitch_controller = rotation.Pitch - 15;
      player.smart_camera_data.processor_desired_pitch = rotation.Pitch - 15;
      player.smart_camera_data.processor_pitch_strength =
        player.smart_camera_data.settings.overall_speed
        * player.smart_camera_data.combat_start_smoothing;
    }
    else if (player.smart_camera_data.pitch_correction_cursor > 0) {
      player.smart_camera_data.processor_set_desired_pitch = true;
      player.smart_camera_data.processor_desired_pitch_controller = rotation.Pitch;
      player.smart_camera_data.processor_desired_pitch = MaxF(rotation.Pitch, -30);
      player.smart_camera_data.processor_pitch_strength =
        player.smart_camera_data.settings.overall_speed;
    }
  }

  function SC_Combat_updateRoll(rotation: EulerAngles) {
    player.smart_camera_data.processor_desired_roll =
      player.smart_camera_data.settings.camera_tilt_intensity
      * AngleDistance(
        player.smart_camera_data.camera_yaw,
        rotation.Yaw
      )
      * 0.03;
    player.smart_camera_data.processor_roll_strength =
      player.smart_camera_data.settings.overall_speed;
  }

  function SC_Combat_updateOffset(
    target_data: SC_CombatTargetData,
    is_mean_position_too_high: bool
  ) {
    player.smart_camera_data.processor_desired_offset = Vector(
      // x axis: horizontal position, left to right
      player.smart_camera_data.settings.camera_horizontal_position,
      // y axis: horizontal position, front to back
      ClampF(
        4
          - player.smart_camera_data.settings.camera_zoom
          + target_data.offset_from_targets_in_back
          + ((int)is_mean_position_too_high * -1),
        -player.smart_camera_data.settings.camera_zoom_max,
        player.smart_camera_data.settings.camera_zoom_max
      ),
      // z axis: vertical position, bottom to top
      ClampF(
        player.smart_camera_data.settings.camera_height
          + ((int)is_mean_position_too_high * 0.2)
          + target_data.lower_pitch_amount * 1.5 * player.smart_camera_data.pitch_correction_cursor,
        -player.smart_camera_data.settings.camera_height_max,
        player.smart_camera_data.settings.camera_height_max
      )
    );
  }
}

state SC_Exploration in SC_processor {
  event OnEnterState(prevStateName: name) {
    player.smart_camera_data.processor_active_state = 'SC_Exploration';

    this.SC_Exploration_update();
  }

  latent function SC_Exploration_update() {
    var absolute_angle_distance: float;
    var angle_distance: float;
    var delta: float;
    var feet_distance: float;
    var feet_offset: Vector;
    var player_speed: float;
    var rotation: EulerAngles;
    var rotation_tendency_curved: float;

    while (true) {
      delta = parent.frameDelta();

      if (parent.pickState() != 'SC_Exploration') {
        parent.GoToState(parent.pickState());
        return;
      }

      if (!player.smart_camera_data.settings.is_enabled_in_exploration) {
        player.smart_camera_data.processor_camera_active = false;
        SleepOneFrame();
        continue;
      }

      this.SC_Exploration_beginFrame();

      feet_distance = 0;
      feet_offset = Vector(0, 0, 0);

      this.SC_Exploration_updateRotation(rotation, angle_distance, absolute_angle_distance);
      this.SC_Exploration_updateInteraction(delta, rotation, player_speed);
      this.SC_Exploration_updateSmoothing(delta);
      this.SC_Exploration_updateTendency(
        delta,
        player_speed,
        absolute_angle_distance,
        rotation_tendency_curved
      );
      this.SC_Exploration_updateShake(delta, player_speed, feet_distance, feet_offset);
      this.SC_Exploration_updateYaw(player_speed, absolute_angle_distance, rotation_tendency_curved);
      this.SC_Exploration_updateRoll();
      this.SC_Exploration_updateLocalOffsets(
        delta,
        angle_distance,
        absolute_angle_distance,
        player_speed
      );
      this.SC_Exploration_updateDesiredOffset(feet_offset, feet_distance, player_speed);

      SleepOneFrame();
    }
  }

  function SC_Exploration_beginFrame() {
    player.smart_camera_data.processor_camera_active = true;
    player.smart_camera_data.processor_configure_camera = true;
    player.smart_camera_data.processor_desired_position = thePlayer.GetWorldPosition();
    player.smart_camera_data.processor_desired_distance = 3.5f;
    player.smart_camera_data.processor_offset_strength = 1;
    player.smart_camera_data.processor_set_desired_heading = true;
    player.smart_camera_data.processor_set_desired_pitch = false;
    player.smart_camera_data.processor_yaw_strength = 0;
    player.smart_camera_data.processor_pitch_strength = 0;

    player.smart_camera_data.combat_look_at_position.X = 0;
    player.smart_camera_data.combat_look_at_position.Y = 0;
  }

  function SC_Exploration_updateRotation(
    out rotation: EulerAngles,
    out angle_distance: float,
    out absolute_angle_distance: float
  ) {
    rotation.Yaw = player.smart_camera_data.camera_yaw;
    rotation.Pitch = player.smart_camera_data.camera_pitch;
    rotation.Roll = player.smart_camera_data.camera_roll;

    angle_distance = AngleDistance(
      rotation.Yaw,
      player.GetHeading()
    );
    absolute_angle_distance = AbsF(angle_distance);
  }

  function SC_Exploration_updateInteraction(
    delta: float,
    out rotation: EulerAngles,
    out player_speed: float
  ) {
    var player_velocity: Vector;
    var position_offset: Vector;

    if (player.GetPlayerAction() == PEA_ExamineGround) {
      SC_applyClueInteractionOffset(
        rotation,
        position_offset,
        player
      );
    }

    player_velocity = VecNormalize(
      player.GetMovingAgentComponent().GetVelocity()
    );
    player_speed = player
      .GetMovingAgentComponent()
      .GetSpeed();

    rotation = SC_getUpdatedRotationToLookAtTarget(
      rotation,
      player,
      delta,
      player_speed
    );
  }

  function SC_Exploration_updateSmoothing(delta: float) {
    player.smart_camera_data.exploration_start_smoothing = LerpF(
      0.33 * delta,
      player.smart_camera_data.exploration_start_smoothing,
      1
    );
    player.smart_camera_data.combat_start_smoothing = 0;
  }

  function SC_Exploration_updateTendency(
    delta: float,
    player_speed: float,
    absolute_angle_distance: float,
    out rotation_tendency_curved: float
  ) {
    SC_updateCursor(
      delta,
      player.smart_camera_data.yaw_correction_cursor,
      player_speed > 0
    );

    // two LERPs, one that increases it quickly if the player is moving, the other
    // that LERPs the tendency towards zero.
    //
    // The value is in the [-1;1] range
    player.smart_camera_data.exploration_rotation_tendency = ClampF(
      0,
      1,
      LerpAngleF(
        delta * player_speed * player_speed,
        player.smart_camera_data.exploration_rotation_tendency,
        absolute_angle_distance / 120
      )
    );
    player.smart_camera_data.exploration_rotation_tendency = LerpAngleF(
      delta * 25,
      player.smart_camera_data.exploration_rotation_tendency,
      0
    );

    rotation_tendency_curved = LogF(
      AbsF(
        player.smart_camera_data.exploration_rotation_tendency
      ) + 2
    )
      * AbsF(
        player.smart_camera_data.exploration_rotation_tendency
      );
  }

  function SC_Exploration_updateShake(
    delta: float,
    player_speed: float,
    out feet_distance: float,
    out feet_offset: Vector
  ) {
    if (player.smart_camera_data.settings.exploration_shake_intensity > 0) {
      feet_offset = VecNormalize(
        thePlayer.GetBoneWorldPositionByIndex(
          player.smart_camera_data.player_bone_index_lfoot
        )
          - thePlayer.GetBoneWorldPositionByIndex(
            player.smart_camera_data.player_bone_index_rfoot
          )
      );

      feet_distance = VecDistance2D(
        thePlayer.GetBoneWorldPositionByIndex(
          player.smart_camera_data.player_bone_index_lfoot
        ),
        thePlayer.GetBoneWorldPositionByIndex(
          player.smart_camera_data.player_bone_index_rfoot
        )
      );

      // the cursor goes up faster than it goes down. Over time this cursor will
      // store the highest distance then slowly go back to lower values and quickly
      // back to higher ones.
      player.smart_camera_data.feet_distance_cursor = LerpF(
        delta * (1
        // 1 if current value is < than cursor, 0 if greater
          - (float)(feet_distance < player.smart_camera_data.feet_distance_cursor) * 0.7),
        player.smart_camera_data.feet_distance_cursor,
        feet_distance
      );

      player.smart_camera_data.processor_desired_pitch =
        player.smart_camera_data.camera_pitch + (feet_distance / player.smart_camera_data.feet_distance_cursor - 0.84)
        // * (player.smart_camera_data.feet_distance_cursor / feet_distance)
          * 0.25 * player_speed * 2 * player.smart_camera_data.settings.exploration_shake_intensity;
      player.smart_camera_data.processor_pitch_strength =
        player.smart_camera_data.settings.overall_speed;
    }
  }

  function SC_Exploration_updateYaw(
    player_speed: float,
    absolute_angle_distance: float,
    rotation_tendency_curved: float
  ) {
    // when the player turns around, moves the camera if the player heading is
    // different than the camera heading. But only after a 90 degrees difference.
    // Acts the same way as the Elden Ring camera.
    if (
      player_speed > 0 &&
      player.smart_camera_data.settings.exploration_autocenter_enabled
    ) {
      // while the player is handling the right axis stick, the yaw correction is
      // progressively disabled
      if (theInput.GetActionValue(
        'GI_AxisRightX'
      ) + theInput.GetActionValue('GI_AxisRightY') != 0) {
        player.smart_camera_data.yaw_correction_cursor = -2;
      }

      player.smart_camera_data.processor_desired_yaw = player.GetHeading();
      player.smart_camera_data.processor_yaw_strength = player_speed
        // * player_speed // squared value on purpose
          * (1 + rotation_tendency_curved * 0.5)
        // the value of the cursor also controls the strength of the correction,
        // the cursor's value is also updated if the player is manually tweaking
        // the camera.
          * MaxF(
          player.smart_camera_data.yaw_correction_cursor,
          0
        )
        // a number that reaches zero once the angle distance reaches 120, this
        // disables the autocenter the closer Geralt goes towards the camera.
        // For example when you do a 180 degrees turn the camera should not auto
        // center.
        //
        // the -0.15 adds a 10% dead angle where the camera doesn't move when in
        // the center.
          * MaxF(
          absolute_angle_distance / 120 - 0.15,
          0
        )
        // then the opposite, reaches 0 when the camera is at max angle
          * MaxF(1 - absolute_angle_distance / 120 - 0.1, 0);
    }
  }

  function SC_Exploration_updateRoll() {
    player.smart_camera_data.processor_desired_roll = 0;
    player.smart_camera_data.processor_roll_strength =
      player.smart_camera_data.settings.overall_speed;
  }

  function SC_Exploration_updateLocalOffsets(
    delta: float,
    angle_distance: float,
    absolute_angle_distance: float,
    player_speed: float
  ) {
    // the value is lerped as it can quickly change when the player walks towards
    // the camera and goes from left to right.
    if (player.smart_camera_data.settings.exploration_autocenter_enabled) {
      player.smart_camera_data.exploration_local_x_offset = LerpF(
        delta,
        player.smart_camera_data.exploration_local_x_offset,
        // x axis: horizontal position, left to right
        // the values were originally designed for a 2560 ultrawide,
        // going down to 75% brings it to a 1920 regular screen.
        // Multiplying it again by 1.33 will bring it back to regular values
        0.75
          * ClampF(angle_distance, -60, 60)
          * (1 - 180 / (absolute_angle_distance + 0.001))
          * 0.125
          * MinF(player_speed, 3.0)
          * AbsF(
          player.smart_camera_data.exploration_rotation_tendency
        )
          * 0.5
      );

      player.smart_camera_data.exploration_local_y_offset = LerpF(
        delta,
        player.smart_camera_data.exploration_local_y_offset,
        // y axis: horizontal position, front to back
        absolute_angle_distance * -0.005 * player_speed
      );
    }
  }

  function SC_Exploration_updateDesiredOffset(
    feet_offset: Vector,
    feet_distance: float,
    player_speed: float
  ) {
    player.smart_camera_data.processor_desired_offset = Vector(
      // x axis: horizontal position, left to right
      player.smart_camera_data.exploration_local_x_offset
        * player.smart_camera_data.settings.exploration_offset_intensity,
      // y axis: horizontal position, front to back
      player.smart_camera_data.exploration_local_y_offset
      // cannot go higher than 1, otherwise the camera goes way too far
        * MinF(
        1.0,
        player.smart_camera_data.settings.exploration_offset_intensity
      ),
      // z axis: vertical position, bottom to top
      feet_offset.Y
        * (feet_distance / player.smart_camera_data.feet_distance_cursor - 0.84)
        * 0.025
        * player_speed
    );
  }
}
