/**
 * The horse camera state: the horse computations run here, one iteration per
 * frame, while the CR4PlayerStateHorseRiding ticks only write the camera's
 * current state and apply the desired values computed by this state.
 */
state SC_Horse in SC_processor {
  event OnEnterState(prevStateName: name) {
    player.smart_camera_data.processor_active_state = 'SC_Horse';

    // forces a bone index refetch on the first iteration, previously done
    // through previous_camera_mode.
    player.smart_camera_data.horse_bone_index_pelvis = -999;

    this.SC_Horse_update();
  }

  event OnLeaveState(nextStateName: name) {
    // the exploration camera zeroes the camera's roll angle on its first tick
    // after the horse camera.
    player.smart_camera_data.processor_reset_roll = true;
  }

  latent function SC_Horse_update() {
    var absolute_angle_distance: float;
    var angle_distance: float;
    var delta: float;
    var horse: W3HorseComponent;
    var horse_speed: float;

    while (true) {
      delta = parent.frameDelta();

      if (parent.pickState() != 'SC_Horse') {
        parent.GoToState(parent.pickState());
        return;
      }

      horse = player.smart_camera_data.processor_horse_component;
      if (!horse) {
        SleepOneFrame();
        continue;
      }

      this.SC_Horse_beginFrame();
      this.SC_Horse_updateBones(delta, horse);
      this.SC_Horse_updateCursors(delta);
      this.SC_Horse_updateAutoCenter(horse, horse_speed, angle_distance, absolute_angle_distance);
      this.SC_Horse_updatePitch(horse, horse_speed);
      this.SC_Horse_updateYaw(horse, horse_speed, absolute_angle_distance);
      this.SC_Horse_updateRoll(horse_speed, angle_distance);
      this.SC_Horse_updateZoom(horse, horse_speed, absolute_angle_distance);

      SleepOneFrame();
    }
  }

  function SC_Horse_beginFrame() {
    player.smart_camera_data.processor_camera_active = true;
    player.smart_camera_data.processor_configure_camera = false;
    player.smart_camera_data.processor_set_desired_heading = false;
    player.smart_camera_data.processor_set_desired_pitch = false;
    player.smart_camera_data.processor_yaw_strength = 0;
    player.smart_camera_data.processor_pitch_strength = 0;
    player.smart_camera_data.processor_roll_strength = 0;
    player.smart_camera_data.processor_offset_strength = 1;
  }

  function SC_Horse_updateBones(delta: float, horse: W3HorseComponent) {
    player.smart_camera_data.time_before_bone_fetch -= delta;
    if (
      player.smart_camera_data.time_before_bone_fetch <= 0 ||
      player.smart_camera_data.horse_bone_index_pelvis <= -999
    ) {
      player.smart_camera_data.time_before_bone_fetch = 10;

      if (!player.smart_camera_data.settings_fetched) {
        player.smart_camera_data.settings_fetched = true;
        SC_reloadSettings(player.smart_camera_data.settings);
      }

      player.smart_camera_data.horse_bone_index_torso = horse
        .GetEntity()
        .GetBoneIndex('head');
      player.smart_camera_data.horse_bone_index_pelvis = horse
        .GetEntity()
        .GetBoneIndex('pelvis');
    }
  }

  function SC_Horse_updateCursors(delta: float) {
    player.smart_camera_data.camera_disable_cursor = SC_updateCursor(
      delta * 0.5,
      player.smart_camera_data.camera_disable_cursor,
      player.IsInCombat()
    );
  }

  function SC_Horse_updateAutoCenter(
    horse: W3HorseComponent,
    out horse_speed: float,
    out angle_distance: float,
    out absolute_angle_distance: float
  ) {
    horse_speed = horse.InternalGetSpeed();
    angle_distance = AngleDistance(
      player.smart_camera_data.camera_yaw,
      horse.GetHeading()
    );
    absolute_angle_distance = AbsF(angle_distance);

    if (angle_distance * angle_distance < (4 + horse_speed) * (4 + horse_speed)) {
      player.smart_camera_data.horse_auto_center_enabled = true;
      // crashes the game, but it's supposed to solve the off camera when loading
      // while on horse back.
      // theGame.ActivateHorseCamera(true, 0.f, true);
    }
    else if (!theInput.LastUsedGamepad()) {
      player.smart_camera_data.horse_auto_center_enabled = false;
    }

    if (theInput.GetActionValue('GI_AxisRightX') != 0) {
      player.smart_camera_data.horse_auto_center_enabled = false;
    }
  }

  function SC_Horse_updatePitch(horse: W3HorseComponent, horse_speed: float) {
    var pelvis_torso_angle: EulerAngles;

    if (
      player.smart_camera_data.camera_disable_cursor < 0 &&
      horse_speed > 0 &&
      player.smart_camera_data.horse_auto_center_enabled &&
      player.smart_camera_data.horse_bone_index_pelvis > 0
    ) {
      pelvis_torso_angle = VecToRotation(
        horse
          .GetEntity()
          .GetBoneWorldPositionByIndex(
            player.smart_camera_data.horse_bone_index_pelvis
          )
          - horse
            .GetEntity()
            .GetBoneWorldPositionByIndex(
              player.smart_camera_data.horse_bone_index_torso
            )
      );

      player.smart_camera_data.processor_desired_pitch = pelvis_torso_angle.Pitch - 15;
      player.smart_camera_data.processor_pitch_strength =
        2.0
        * player.smart_camera_data.settings.overall_speed / (MaxF(
          horse_speed,
          3
        ) + 0.01);
    }
  }

  function SC_Horse_updateYaw(
    horse: W3HorseComponent,
    horse_speed: float,
    absolute_angle_distance: float
  ) {
    if (
      player.smart_camera_data.camera_disable_cursor < 0 &&
      horse_speed > 0 &&
      player.smart_camera_data.horse_auto_center_enabled
    ) {
      player.smart_camera_data.processor_desired_yaw = horse.GetHeading();
      player.smart_camera_data.processor_yaw_strength =
        player.smart_camera_data.settings.overall_speed
        * horse_speed * 0.5
        * absolute_angle_distance * 0.03
        * player.smart_camera_data.settings.horse_autocenter_speed;
      player.smart_camera_data.processor_set_desired_heading = true;
    }
  }

  function SC_Horse_updateRoll(horse_speed: float, angle_distance: float) {
    if (
      horse_speed > 0 &&
      player.smart_camera_data.horse_auto_center_enabled
    ) {
      player.smart_camera_data.processor_desired_roll =
        player.smart_camera_data.settings.camera_tilt_intensity
        * angle_distance
        * 0.06;
      player.smart_camera_data.processor_roll_strength =
        player.smart_camera_data.settings.overall_speed;
    }
  }

  function SC_Horse_updateZoom(
    horse: W3HorseComponent,
    horse_speed: float,
    absolute_angle_distance: float
  ) {
    var horse_zoom_offset: float;

    // an offset users can set from the menus, the default value is 1, below
    // 1 and the camera gets closer, higher than 1 and its goes further away
    horse_zoom_offset = (-1 * player.smart_camera_data.settings.horse_camera_zoom)
    // the + makes the camera go closer to the horse during angles
      + MinF(
      absolute_angle_distance,
      90
    ) * horse_speed * 0.004 * (float)player.smart_camera_data.horse_auto_center_enabled * player.smart_camera_data.settings.horse_camera_zoom;

    player.smart_camera_data.processor_desired_distance = horse_zoom_offset + 1.5;
    player.smart_camera_data.processor_desired_position = horse
      .GetEntity()
      .GetWorldPosition();
    player.smart_camera_data.processor_desired_offset = Vector(
      // x axis: horizontal position, left to right
      // we place the camera based on the horse's head position.
      0,
      // y axis: horizontal position, front to back
      horse_zoom_offset,
      // z axis: vertical position, bottom to top
      0
    );
  }
}

// diverts the processor to the horse state when the horse camera should be
// active, letting the core's states handle everything else.
@wrapMethod(SC_processor)
function pickState(): name {
  if (
    player.smart_camera_data.settings.is_enabled_on_horse &&
    !player.vehicleCbtMgrAiming &&
    (theInput.LastUsedGamepad() || player.smart_camera_data.settings.is_enabled_with_mouse)
  ) {
    return 'SC_Horse';
  }

  return wrappedMethod();
}

// called by the CR4PlayerStateHorseRiding OnGameCameraPostTick wrap: writes the
// camera's current state for the SC_Horse loop then applies the desired values
// computed by the loop.
@addMethod(SC_processor)
function horseCameraPostTick(
  horse: W3HorseComponent,
  out moveData: SCameraMovementData,
  delta: float
): bool {
  if (!player.smart_camera_data.settings.is_enabled_on_horse) {
    return false;
  }

  if (player.vehicleCbtMgrAiming) {
    return false;
  }

  if (player.smart_camera_data.processor_active_state != 'SC_Horse') {
    return false;
  }

  player.smart_camera_data.camera_position = theCamera.GetCameraPosition();
  player.smart_camera_data.camera_yaw = moveData.pivotRotationValue.Yaw;
  player.smart_camera_data.camera_pitch = moveData.pivotRotationValue.Pitch;
  player.smart_camera_data.camera_roll = moveData.pivotRotationValue.Roll;
  player.smart_camera_data.processor_horse_component = horse;

  this.applyCamera(moveData, delta);

  return true;
}
