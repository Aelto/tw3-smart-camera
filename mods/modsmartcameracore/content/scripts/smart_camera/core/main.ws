function SC_onGameCameraTick(
  player: CR4Player,
  out moveData: SCameraMovementData,
  delta: float
): bool {
  var processor: SC_processor;

  processor = player.smart_camera_processor;

  player.smart_camera_data.time_before_bone_fetch -= delta;
  if (player.smart_camera_data.time_before_bone_fetch <= 0) {
    player.smart_camera_data.time_before_bone_fetch = 10;

    if (!player.smart_camera_data.settings_fetched) {
      player.smart_camera_data.settings_fetched = true;
      SC_reloadSettings(player.smart_camera_data.settings);
    }

    player.smart_camera_data.player_bone_index_rfoot = player.GetBoneIndex(
      'r_foot'
    );
    player.smart_camera_data.player_bone_index_lfoot = player.GetBoneIndex(
      'l_foot'
    );
  }

  /////////////////////////
  // Camera state output //
  /////////////////////////
  //#region camera state output
  // the current position and rotation of the camera are written back into
  // smart_camera_data so the processor's state loops can adjust their next
  // calculations based on them.
  player.smart_camera_data.camera_position = theCamera.GetCameraPosition();
  player.smart_camera_data.camera_yaw = moveData.pivotRotationValue.Yaw;
  player.smart_camera_data.camera_pitch = moveData.pivotRotationValue.Pitch;
  player.smart_camera_data.camera_roll = moveData.pivotRotationValue.Roll;

  // one-shot roll reset when leaving the horse camera, previously handled
  // through previous_camera_mode.
  if (player.smart_camera_data.processor_reset_roll) {
    player.smart_camera_data.processor_reset_roll = false;
    moveData.pivotRotationValue.Roll = 0;
  }
  //#endregion camera state output

  if (
    !player.smart_camera_data.settings.is_enabled_in_combat &&
    !player.smart_camera_data.settings.is_enabled_in_exploration
  ) {
    return false;
  }

  if (
    thePlayer.IsCameraLockedToTarget() ||
    thePlayer.IsCurrentSignChanneled() &&
    thePlayer.GetCurrentlyCastSign() == ST_Igni
  ) {
    return false;
  }

  if (!theInput.LastUsedGamepad()) {
    if (!player.smart_camera_data.settings.is_enabled_with_mouse) {
      return false;
    }

    if (
      theInput.GetActionValue('GI_MouseDampX') != 0 ||
      theInput.GetActionValue('GI_MouseDampY') != 0
    ) {
      player.smart_camera_data.camera_disable_cursor = 1;
    }
  }

  if (!processor || !player.smart_camera_data.processor_camera_active) {
    return false;
  }

  // the processor's active state loop wrote the desired camera values, only
  // their application to the camera happens here.
  processor.applyCamera(moveData, delta);

  return false;
}

function SC_getClosestPosition(
  origin: Vector,
  positions: array<Vector>
): Vector {
  var closest_distance: float;
  var current_distance: float;
  var position: Vector;
  var i: int;

  if (positions.Size() == 0) {
    return origin;
  }

  closest_distance = VecDistanceSquared2D(
    origin,
    positions[0]
  );

  for (i = 0; i < positions.Size(); i += 1) {
    current_distance = VecDistanceSquared2D(
      origin,
      positions[i]
    );

    if (current_distance < closest_distance) {
      closest_distance = current_distance;
      position = positions[i];
    }
  }

  return position;
}

function SC_getPositionsAroundOrigin(
  origin: Vector,
  positions: array<Vector>,
  radius: float
): array<Vector> {
  var output: array<Vector>;
  var i: int;

  radius *= radius;

  for (i = 0; i < positions.Size(); i += 1) {
    if (VecDistanceSquared2D(
      origin,
      positions[i]
    ) <= radius) {
      output.PushBack(positions[i]);
    }
  }

  return output;
}
