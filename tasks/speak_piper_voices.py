#!/usr/bin/env python3
#
# Speak test phrases with piper voices through the spiel-enabled orca snap,
# installing each voice's snap component on demand first. This is the script
# the workshops' speak action runs (.workshop/), e.g.:
#
#   workshop run silent speak                                # every voice
#   workshop run silent speak en_GB-alan-medium              # one voice
#   workshop run silent speak en_GB-alan-medium fr_FR-siwis-medium
#
# Voice identifiers are as shown by `orca-spiel.spiel -V`
# (<locale with _>-<name>, e.g. en_GB-alan-medium); with none given, the
# PIPER_VOICES environment variable's voices are spoken if it is set, and
# otherwise every voice in speech-provider-piper/voices.yaml. The snaps must
# already be installed and connected (the test action does that), and
# components must have been built into output/snaps (make build).
#
# Verifies each requested voice in the D-Bus request, and can also validate
# captured audio when PIPER_CAPTURE_AUDIO=1.

import os
import shlex
import signal
import sys
import wave
from pathlib import Path

import yaml
from piper_speech import SpeechCheckError, handle_sigterm, verify_voice

VOICES_YAML = os.path.join("speech-provider-piper", "voices.yaml")


def main(argv):
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    snap_output_dir = Path(os.environ.get("SNAP_OUTPUT_DIR", "output/snaps"))
    capture_audio = os.environ.get("PIPER_CAPTURE_AUDIO") == "1"

    with open(VOICES_YAML) as file:
        catalog = yaml.safe_load(file)
    # Every voice identifier defined in the catalog.
    voices = [
        f"{locale.replace('-', '_')}-{voice}"
        for locale, locale_catalog in catalog.items()
        for voice in locale_catalog["voices"]
    ]

    # PIPER_VOICES selects the default subset, e.g. via
    # `workshop run --env PIPER_VOICES=... <workshop> test|speak`.
    requested = argv[1:] or shlex.split(os.environ.get("PIPER_VOICES", "")) or voices
    for voice in requested:
        if voice not in voices:
            print(
                f"unknown voice '{voice}'; valid voices:\n" + "\n".join(voices),
                file=sys.stderr,
            )
            return 1

    previous_sigterm_handler = signal.signal(signal.SIGTERM, handle_sigterm)
    try:
        for voice in requested:
            try:
                stats = verify_voice(voice, capture_audio, snap_output_dir)
            except (SpeechCheckError, OSError, EOFError, wave.Error) as error:
                print(f"{voice}: {error}", file=sys.stderr)
                return 1

            if stats is not None:
                print(
                    f"{voice}: verified Piper request and audio "
                    f"(RMS {stats.rms:.2f}, peak {stats.peak})"
                )
            else:
                print(f"{voice}: verified Piper request")
    finally:
        signal.signal(signal.SIGTERM, previous_sigterm_handler)

    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
