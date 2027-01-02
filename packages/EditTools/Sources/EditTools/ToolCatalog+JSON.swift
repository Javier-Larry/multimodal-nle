// swiftlint:disable file_length line_length
// One JSON literal keeps every tool schema in a single diffable block that
// mirrors docs/spec/agent-tools.yaml line for line.
import Foundation

// The JSON is split out so the schemas stay readable. Times are exact
// rationals (`{num, den}`, seconds) and ranges are half-open `[start, end)`;
// repeating that in every tool would waste prompt tokens, so the system prompt
// explains the conventions once.
extension ToolCatalog {
    static let catalogJSON = #"""
    {
      "defs": {
        "rational": {
          "type": "object",
          "additionalProperties": false,
          "required": ["num", "den"],
          "properties": {
            "num": {"type": "integer", "description": "Numerator. Seconds are num/den; 1.5s at 30fps is {\"num\":45,\"den\":30}."},
            "den": {"type": "integer", "minimum": 1, "description": "Positive denominator, usually the project frame rate."}
          }
        },
        "range": {
          "type": "object",
          "additionalProperties": false,
          "required": ["start", "end"],
          "properties": {
            "start": {"$ref": "rational"},
            "end": {"$ref": "rational", "description": "Exclusive end; the range length is end - start."}
          }
        },
        "easing": {"type": "string", "enum": ["linear", "ease_in", "ease_out", "ease_in_out"]},
        "transform_patch": {
          "type": "object",
          "additionalProperties": false,
          "minProperties": 1,
          "properties": {
            "position_x": {"type": "number", "description": "Fraction of render width; positive moves right."},
            "position_y": {"type": "number", "description": "Fraction of render height; positive moves down."},
            "scale": {"type": "number", "exclusiveMinimum": 0},
            "rotation_degrees": {"type": "number", "description": "Clockwise rotation."},
            "opacity": {"type": "number", "minimum": 0, "maximum": 1}
          }
        },
        "color_grade_rgb": {
          "type": "object",
          "additionalProperties": false,
          "required": ["red", "green", "blue"],
          "properties": {
            "red": {"type": "number", "minimum": -1, "maximum": 4},
            "green": {"type": "number", "minimum": -1, "maximum": 4},
            "blue": {"type": "number", "minimum": -1, "maximum": 4}
          }
        },
        "color_patch": {
          "type": "object",
          "additionalProperties": false,
          "minProperties": 1,
          "properties": {
            "exposure": {"type": "number", "minimum": -4, "maximum": 4, "description": "Stops of exposure."},
            "contrast": {"type": "number", "minimum": -1, "maximum": 1},
            "saturation": {"type": "number", "minimum": 0, "maximum": 2},
            "temperature": {"type": "number", "minimum": -1, "maximum": 1, "description": "Positive warms the picture."},
            "tint": {"type": "number", "minimum": -1, "maximum": 1},
            "lift": {"$ref": "color_grade_rgb", "description": "Shadows offset; neutral 0 per channel."},
            "gamma": {"$ref": "color_grade_rgb", "description": "Midtone power; neutral 1 per channel."},
            "gain": {"$ref": "color_grade_rgb", "description": "Highlight multiplier; neutral 1 per channel."}
          }
        },
        "audio_keyframe": {
          "type": "object",
          "additionalProperties": false,
          "required": ["time", "gain"],
          "properties": {
            "time": {"$ref": "rational", "description": "Clip-local destination time."},
            "gain": {"type": "number", "minimum": 0, "maximum": 1},
            "easing": {"$ref": "easing"}
          }
        },
        "audio_patch": {
          "type": "object",
          "additionalProperties": false,
          "minProperties": 1,
          "properties": {
            "gain": {"type": "number", "minimum": 0, "maximum": 1},
            "fade_in": {"$ref": "rational"},
            "fade_out": {"$ref": "rational"},
            "volume_keyframes": {
              "type": "array",
              "items": {"$ref": "audio_keyframe"},
              "description": "Omit to keep automation; [] clears it."
            }
          }
        },
        "transform_keyframe": {
          "type": "object",
          "additionalProperties": false,
          "required": ["time", "value"],
          "properties": {
            "time": {"$ref": "rational", "description": "Clip-local destination time."},
            "value": {"type": "number"},
            "easing": {"$ref": "easing"}
          }
        },
        "transform_track": {
          "type": "object",
          "additionalProperties": false,
          "required": ["property", "keyframes"],
          "properties": {
            "property": {
              "type": "string",
              "enum": ["position_x", "position_y", "scale", "rotation_degrees", "opacity"]
            },
            "keyframes": {"type": "array", "minItems": 1, "items": {"$ref": "transform_keyframe"}}
          }
        },
        "animation": {
          "type": "object",
          "additionalProperties": false,
          "required": ["tracks"],
          "properties": {
            "tracks": {"type": "array", "minItems": 1, "items": {"$ref": "transform_track"}}
          }
        },
        "transition": {
          "type": "object",
          "additionalProperties": false,
          "required": ["kind", "duration"],
          "properties": {
            "kind": {"type": "string", "enum": ["cross_dissolve", "wipe", "slide"]},
            "duration": {"$ref": "rational", "description": "Must fit the handles of both neighbours."}
          }
        },
        "lut": {
          "type": "object",
          "additionalProperties": false,
          "required": ["path", "grid_size"],
          "properties": {
            "path": {"type": "string", "minLength": 1, "maxLength": 4096, "description": "Absolute .cube path."},
            "grid_size": {"type": "integer", "minimum": 2, "maximum": 64},
            "strength": {"type": "number", "minimum": 0, "maximum": 1}
          }
        },
        "color_rgb": {
          "type": "object",
          "additionalProperties": false,
          "required": ["red", "green", "blue"],
          "properties": {
            "red": {"type": "number", "minimum": 0, "maximum": 1},
            "green": {"type": "number", "minimum": 0, "maximum": 1},
            "blue": {"type": "number", "minimum": 0, "maximum": 1}
          }
        },
        "chroma_key": {
          "type": "object",
          "additionalProperties": false,
          "properties": {
            "key_color": {"$ref": "color_rgb"},
            "tolerance": {"type": "number", "minimum": 0, "maximum": 1},
            "softness": {"type": "number", "minimum": 0, "maximum": 1},
            "spill": {"type": "number", "minimum": 0, "maximum": 1}
          }
        },
        "mask_point": {
          "type": "object",
          "additionalProperties": false,
          "required": ["x", "y"],
          "properties": {
            "x": {"type": "number", "minimum": 0, "maximum": 1},
            "y": {"type": "number", "minimum": 0, "maximum": 1}
          }
        },
        "mask": {
          "type": "object",
          "additionalProperties": false,
          "required": ["points"],
          "properties": {
            "id": {"type": "string", "description": "Optional stable id; generated when omitted."},
            "points": {"type": "array", "minItems": 3, "maxItems": 256, "items": {"$ref": "mask_point"}},
            "feather": {"type": "number", "minimum": 0, "maximum": 0.5},
            "is_inverted": {"type": "boolean"}
          }
        },
        "speed": {
          "type": "object",
          "additionalProperties": false,
          "required": ["num", "den"],
          "properties": {
            "num": {"type": "integer", "minimum": 1},
            "den": {"type": "integer", "minimum": 1}
          }
        },
        "clip_text": {
          "type": "object",
          "additionalProperties": false,
          "required": ["content"],
          "properties": {
            "content": {"type": "string", "minLength": 1, "maxLength": 2000, "description": "Line breaks with \n."},
            "font_name": {"type": "string", "maxLength": 200},
            "font_size": {"type": "number", "minimum": 0.02, "maximum": 0.4, "description": "Fraction of render height. Subtitles are about 0.055."},
            "color": {"$ref": "color_rgb"},
            "alignment": {"type": "string", "enum": ["left", "center", "right"]},
            "stroke_width": {"type": "number", "minimum": 0, "maximum": 0.1},
            "stroke_color": {"$ref": "color_rgb"},
            "background_color": {"$ref": "color_rgb"},
            "background_opacity": {"type": "number", "minimum": 0, "maximum": 1},
            "gradient_end_color": {"$ref": "color_rgb"},
            "vertical_alignment": {"type": "string", "enum": ["top", "center", "bottom"]},
            "background_corner_radius": {"type": "number", "minimum": 0, "maximum": 2},
            "background_padding": {"type": "number", "minimum": 0, "maximum": 2},
            "shadow_color": {"$ref": "color_rgb"},
            "shadow_opacity": {"type": "number", "minimum": 0, "maximum": 1},
            "shadow_blur": {"type": "number", "minimum": 0, "maximum": 1},
            "shadow_offset_x": {"type": "number", "minimum": -0.5, "maximum": 0.5},
            "shadow_offset_y": {"type": "number", "minimum": -0.5, "maximum": 0.5},
            "line_spacing": {"type": "number", "minimum": 0, "maximum": 1},
            "kerning": {"type": "number", "minimum": -0.2, "maximum": 1},
            "max_width_fraction": {"type": "number", "minimum": 0.05, "maximum": 1, "description": "Fraction of render width the text frame may occupy. Omit for the default 0.9."},
            "max_height_fraction": {"type": "number", "minimum": 0.05, "maximum": 1, "description": "Fraction of render height the text frame may occupy. Omit for the default 0.86."}
          }
        }
      },
      "tools": [
        {
          "name": "get_timeline",
          "summary": "Read the project snapshot; never changes the version.",
          "description": "Read the whole project, or one sequence when sequence_id is supplied. Read-only: expected_timeline_version is ignored and the version does not change, so a stale caller can resync before editing.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": [],
            "properties": {
              "sequence_id": {"type": "string", "description": "Optional; also returns that sequence."}
            }
          }
        },
        {
          "name": "insert_clip",
          "summary": "Insert media and ripple later clips right.",
          "description": "Insert a clip at a destination time and ripple later clips on that track right. A clip under the insertion point is split; the left part keeps its id, the right gets a new one. source_range is the media window, destination is where it starts on the timeline.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "track_id", "asset_id", "source_range", "destination"],
            "properties": {
              "sequence_id": {"type": "string"},
              "track_id": {"type": "string"},
              "asset_id": {"type": "string"},
              "source_range": {"$ref": "range"},
              "destination": {"$ref": "rational"},
              "clip_id": {"type": "string", "description": "Optional caller-supplied id."}
            }
          }
        },
        {
          "name": "overwrite_clip",
          "summary": "Overwrite a destination range without moving later clips.",
          "description": "Place media over a destination range without moving later clips. Overlapping clips are trimmed or split; split right-hand parts get new ids. Use it to replace a section in place.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "track_id", "asset_id", "source_range", "dest_range"],
            "properties": {
              "sequence_id": {"type": "string"},
              "track_id": {"type": "string"},
              "asset_id": {"type": "string"},
              "source_range": {"$ref": "range"},
              "dest_range": {"$ref": "range"},
              "clip_id": {"type": "string"}
            }
          }
        },
        {
          "name": "ripple_delete",
          "summary": "Delete a range and close the gap.",
          "description": "Remove a destination range on one track and shift later clips left. This is the tool for cutting a section out (for example a sentence the user does not want).",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "track_id", "range"],
            "properties": {
              "sequence_id": {"type": "string"},
              "track_id": {"type": "string"},
              "range": {"$ref": "range"}
            }
          }
        },
        {
          "name": "trim_clip",
          "summary": "Set source and destination ranges together.",
          "description": "Replace a clip's source and destination ranges. Both durations must match. Overlapping a neighbour is rejected, never trimmed implicitly; move or shorten the neighbour first.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "source_range", "dest_range"],
            "properties": {
              "clip_id": {"type": "string"},
              "source_range": {"$ref": "range"},
              "dest_range": {"$ref": "range", "description": "Same length as source_range divided by speed."}
            }
          }
        },
        {
          "name": "split_clip",
          "summary": "Razor one clip at a time.",
          "description": "Split one clip at a destination time strictly inside it. The left part keeps its id; the new right-hand id is returned in result.clip_ids.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "at"],
            "properties": {
              "clip_id": {"type": "string"},
              "at": {"$ref": "rational", "description": "Destination time inside the clip."}
            }
          }
        },
        {
          "name": "slide_clip",
          "summary": "Move a clip in time without changing its content.",
          "description": "Move a clip to a new destination start; the source window is unchanged. Overlap with a neighbour is rejected.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "to"],
            "properties": {
              "clip_id": {"type": "string"},
              "to": {"$ref": "rational", "description": "New destination start."}
            }
          }
        },
        {
          "name": "slip_clip",
          "summary": "Change which part of the media a clip shows.",
          "description": "Shift a clip's source window without moving it on the timeline. Bounds are checked against zero and the optional asset_range.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "by"],
            "properties": {
              "clip_id": {"type": "string"},
              "by": {"$ref": "rational", "description": "Signed source-window delta."},
              "asset_range": {"$ref": "range", "description": "Optional full asset bounds."}
            }
          }
        },
        {
          "name": "add_marker",
          "summary": "Add a named sequence marker.",
          "description": "Add a sequence marker. Markers never affect clip layout; use them to label sections or leave notes for the user.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "time"],
            "properties": {
              "sequence_id": {"type": "string"},
              "time": {"$ref": "rational"},
              "name": {"type": "string"},
              "color": {"type": "string", "enum": ["blue", "green", "orange", "red", "purple"]}
            }
          }
        },
        {
          "name": "remove_marker",
          "summary": "Remove a marker by id.",
          "description": "Remove a sequence marker by id.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "marker_id"],
            "properties": {
              "sequence_id": {"type": "string"},
              "marker_id": {"type": "string"}
            }
          }
        },
        {
          "name": "add_track",
          "summary": "Add an empty video or audio track.",
          "description": "Add an empty track. Video tracks go on top; audio tracks append below. result.track_id identifies the new track.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "kind"],
            "properties": {
              "sequence_id": {"type": "string"},
              "kind": {"type": "string", "enum": ["video", "audio"]},
              "name": {"type": "string"}
            }
          }
        },
        {
          "name": "remove_track",
          "summary": "Remove an empty track.",
          "description": "Remove an empty track; non-empty tracks are rejected.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "track_id"],
            "properties": {
              "sequence_id": {"type": "string"},
              "track_id": {"type": "string"}
            }
          }
        },
        {
          "name": "update_track",
          "summary": "Rename, mute, hide, or lock a track.",
          "description": "Update only the supplied track fields: name, is_muted, is_hidden, is_locked. A locked track rejects every clip edit.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "track_id"],
            "properties": {
              "sequence_id": {"type": "string"},
              "track_id": {"type": "string"},
              "name": {"type": "string"},
              "is_muted": {"type": "boolean"},
              "is_hidden": {"type": "boolean"},
              "is_locked": {"type": "boolean"}
            }
          }
        },
        {
          "name": "set_clip_transform",
          "summary": "Patch position, scale, rotation, or opacity.",
          "description": "Patch a clip's transform. Omitted fields keep their value; at least one field is required. Positions are fractions of the frame; rotation is clockwise degrees.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "transform"],
            "properties": {
              "clip_id": {"type": "string"},
              "transform": {"$ref": "transform_patch"}
            }
          }
        },
        {
          "name": "set_clip_blend_mode",
          "summary": "Set how a clip composites over the layers below.",
          "description": "Set how a clip blends over the layers below it.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "blend_mode"],
            "properties": {
              "clip_id": {"type": "string"},
              "blend_mode": {"type": "string", "enum": ["normal", "add", "multiply", "screen"]}
            }
          }
        },
        {
          "name": "set_clip_transition",
          "summary": "Set or clear the transition after a clip.",
          "description": "Set or clear the transition at the cut after a clip. The next video clip must be adjacent; an invalid transition leaves the document unchanged. null clears it.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "transition"],
            "properties": {
              "clip_id": {"type": "string"},
              "transition": {"anyOf": [{"$ref": "transition"}, {"type": "null"}]}
            }
          }
        },
        {
          "name": "set_clip_speed",
          "summary": "Set a constant playback rate.",
          "description": "Set a clip's constant playback rate. The destination duration becomes source duration divided by speed; an overlap with a neighbour is rejected.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "speed"],
            "properties": {
              "clip_id": {"type": "string"},
              "speed": {"$ref": "speed"}
            }
          }
        },
        {
          "name": "set_clip_animation",
          "summary": "Replace or clear transform keyframes.",
          "description": "Replace or clear transform keyframes. Times are clip-local destination time; values hold before the first and after the last keyframe. null clears all keyframes.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "animation"],
            "properties": {
              "clip_id": {"type": "string"},
              "animation": {"anyOf": [{"$ref": "animation"}, {"type": "null"}]}
            }
          }
        },
        {
          "name": "set_clip_audio",
          "summary": "Patch gain, fades, and volume automation.",
          "description": "Patch a clip's gain, fades, and volume automation. Omitted fields keep their value; an empty volume_keyframes array clears automation. Gain is linear 0...1; use automation for ducking music under speech.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "audio"],
            "properties": {
              "clip_id": {"type": "string"},
              "audio": {"$ref": "audio_patch"}
            }
          }
        },
        {
          "name": "set_clip_color",
          "summary": "Patch a clip's primary color grade.",
          "description": "Patch a clip's color grade. Omitted fields keep their value. One linear grade: exposure, contrast, saturation, temperature, tint, lift, gamma, gain.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "color"],
            "properties": {
              "clip_id": {"type": "string"},
              "color": {"$ref": "color_patch"}
            }
          }
        },
        {
          "name": "set_clip_lut",
          "summary": "Attach or clear a .cube LUT.",
          "description": "Attach or clear a .cube LUT reference. Only the path, grid size, and strength are stored; the renderer loads the file. null clears the LUT.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "lut"],
            "properties": {
              "clip_id": {"type": "string"},
              "lut": {"anyOf": [{"$ref": "lut"}, {"type": "null"}]}
            }
          }
        },
        {
          "name": "set_clip_chroma_key",
          "summary": "Set or clear a green/blue-screen key.",
          "description": "Set or clear a chroma key in the Cb/Cr plane; spill suppresses the key color on edges. null clears the key.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "chroma_key"],
            "properties": {
              "clip_id": {"type": "string"},
              "chroma_key": {"anyOf": [{"$ref": "chroma_key"}, {"type": "null"}]}
            }
          }
        },
        {
          "name": "set_clip_masks",
          "summary": "Replace a clip's polygon masks.",
          "description": "Replace a clip's masks. An empty array clears them; multiple masks intersect. Coordinates are normalized; feather is a normalized width.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "masks"],
            "properties": {
              "clip_id": {"type": "string"},
              "masks": {"type": "array", "maxItems": 16, "items": {"$ref": "mask"}}
            }
          }
        },
        {
          "name": "insert_still_clip",
          "summary": "Insert an image as a still clip.",
          "description": "Insert an imported image as a still clip. Defaults to three seconds; stills may be extended by trimming. result.clip_ids reports the new clip.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "track_id", "asset_id", "destination"],
            "properties": {
              "sequence_id": {"type": "string"},
              "track_id": {"type": "string"},
              "asset_id": {"type": "string", "description": "Imported image asset id."},
              "destination": {"$ref": "rational"},
              "duration": {"$ref": "rational", "description": "Defaults to 3 seconds."},
              "clip_id": {"type": "string"}
            }
          }
        },
        {
          "name": "insert_text_clip",
          "summary": "Insert an editable text clip.",
          "description": "Insert an editable text clip. Style is stored on the clip, so set_clip_text can change it later without re-creating the clip.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["sequence_id", "track_id", "destination", "text"],
            "properties": {
              "sequence_id": {"type": "string"},
              "track_id": {"type": "string"},
              "destination": {"$ref": "rational"},
              "duration": {"$ref": "rational", "description": "Defaults to 3 seconds."},
              "text": {"$ref": "clip_text"},
              "clip_id": {"type": "string"}
            }
          }
        },
        {
          "name": "set_clip_text",
          "summary": "Replace a text clip's content or style.",
          "description": "Replace the text content and style of a text clip.",
          "parameters": {
            "type": "object",
            "additionalProperties": false,
            "required": ["clip_id", "text"],
            "properties": {
              "clip_id": {"type": "string"},
              "text": {"$ref": "clip_text"}
            }
          }
        }
      ]
    }
    """#
}
// swiftlint:enable file_length line_length
