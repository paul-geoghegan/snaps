SHELL := /bin/bash
.DEFAULT_GOAL := build

SNAP_OUTPUT_DIR ?= output/snaps

# Set of snaps to build comprises all directories containing a snapcraft.yaml file
SNAPS := $(shell find . -maxdepth 2 -type f -name snapcraft.yaml -printf '%h\n' | sort -u)
# Plain names (without the leading "./") of the snaps above, for use in target names.
SNAP_NAMES := $(notdir $(SNAPS))
# Snaps that require --devmode for now.
DEVMODE_SNAP_NAMES := orca-spiel spiel-it
# Speech provider snaps require the user-daemons feature flag in snapd.
SPEECH_PROVIDER_NAMES := $(filter speech-provider-%,$(SNAP_NAMES))
OTHER_SNAP_NAMES := $(filter-out $(DEVMODE_SNAP_NAMES) $(SPEECH_PROVIDER_NAMES),$(SNAP_NAMES))
# Individual voice identifiers (e.g. en_GB-alan-medium), matching the IDENTIFIER
# column shown by `orca-spiel.spiel -V` and accepted by its -v flag. Defaults to
# every voice in voices.yaml; override it to test a subset, either on the make
# command line (make PIPER_VOICES="en_GB-alan-medium" speak) or via the
# environment, which also lets the workshop test action pass it through:
#   workshop run --env PIPER_VOICES="en_GB-alan-medium" silent test
PIPER_VOICES ?= $(shell yq -r '. as $$root | keys_unsorted[] as $$locale | $$root[$$locale].voices[] | ($$locale | sub("-";"_")) + "-" + .' speech-provider-piper/voices.yaml)

.PHONY: clean clean-snaps build install connect speak test all-snaps connect-orca-spiel \
	enable-user-daemons upload-speech-provider-piper \
	$(SNAPS:%=%-snap) \
	$(SNAPS:%=%-clean) \
	$(SNAP_NAMES:%=install-%)

clean: clean-snaps
	rm -rf "$(SNAP_OUTPUT_DIR)"
	find . -type f -name '*.snap' -delete

# Runs snapcraft clean in each directory containing a snapcraft.yaml file.
$(SNAPS:%=%-clean):
	cd "$(subst -clean,,$@)" && snapcraft clean

clean-snaps: $(SNAPS:%=%-clean)

# speech-provider-piper's snapcraft.yaml is generated: it bundles one voice
# component per voice listed in voices.yaml, appended to the static template.
speech-provider-piper/snapcraft.yaml: speech-provider-piper/snapcraft.yaml.in speech-provider-piper/voices.yaml speech-provider-piper/generate_snapcraft.sh
	cd speech-provider-piper && ./generate_snapcraft.sh > snapcraft.yaml

speech-provider-piper-snap: speech-provider-piper/snapcraft.yaml

# Building a snap just involves calling snapcraft pack in the directory
# containing the snapcraft.yaml file and moving the resulting .snap file to
# the output directory.
$(SNAPS:%=%-snap):
	mkdir -p "$(SNAP_OUTPUT_DIR)"
	cd "$(subst -snap,,$@)" && snapcraft pack </dev/null && shopt -s nullglob && mv *.snap *.comp "$(abspath $(SNAP_OUTPUT_DIR))" || exit 1

all-snaps: $(SNAPS:%=%-snap)

# By default, build all snaps. Piper voice packs are built as components
# alongside speech-provider-piper, so no separate step is needed for them.
build: all-snaps

# Upload the speech-provider-piper snap to the Snap Store. The set of
# components to pass via --component is determined automatically from the
# components section of snapcraft.yaml (which is regenerated whenever
# voices.yaml changes); each one's .comp file is looked up by name in the
# output directory where the snap was built.
upload-speech-provider-piper: speech-provider-piper/snapcraft.yaml
	@shopt -s nullglob; \
	snap=("$(SNAP_OUTPUT_DIR)"/speech-provider-piper_*.snap); \
	[ -e "$$snap" ] || { echo "$@: no speech-provider-piper snap in $(SNAP_OUTPUT_DIR), run: make speech-provider-piper-snap" >&2; exit 1; }; \
	names=($$(yq -r '.components | keys_unsorted[]' $<)); \
	[ "$${#names[@]}" -gt 0 ] || { echo "$@: no components declared in $<" >&2; exit 1; }; \
	args=(); \
	for name in "$${names[@]}"; do \
		comp=("$(SNAP_OUTPUT_DIR)"/speech-provider-piper+"$$name"_*.comp); \
		[ -e "$$comp" ] || { echo "$@: no .comp file for component '$$name' in $(SNAP_OUTPUT_DIR), run: make speech-provider-piper-snap" >&2; exit 1; }; \
		args+=(--component "$$name=$$comp"); \
	done; \
	set -x; \
	snapcraft upload "$$snap" "$${args[@]}"

# orca-spiel and spiel-it snaps require --devmode for now.
$(DEVMODE_SNAP_NAMES:%=install-%):
	@name="$(subst install-,,$@)"; \
	shopt -s nullglob; \
	files=("$(SNAP_OUTPUT_DIR)"/$${name}_*.snap); \
	set -x; \
	sudo snap install --devmode --dangerous "$${files[@]}"

# Speech providers require the user-daemons feature flag in snapd.
enable-user-daemons:
	sudo snap set system experimental.user-daemons=true

# Install any speech-provider-* snap (e.g. speech-provider-piper,
# speech-provider-espeak), ensuring the user-daemons feature flag in snapd is
# enabled first. Piper voice components are not installed here; every
# speak-speech-provider-piper-voice-* target installs the one component it
# speaks with on demand .
$(SPEECH_PROVIDER_NAMES:%=install-%): install-speech-provider-%:
	@shopt -s nullglob; \
	files=("$(SNAP_OUTPUT_DIR)"/speech-provider-$*_*.snap); \
	$(MAKE) enable-user-daemons; \
	set -x; \
	sudo snap install --dangerous "$${files[@]}"

# Install any other top-level snap that doesn't need special handling.
$(OTHER_SNAP_NAMES:%=install-%):
	@name="$(subst install-,,$@)"; \
	shopt -s nullglob; \
	files=("$(SNAP_OUTPUT_DIR)"/$${name}_*.snap); \
	set -x; \
	sudo snap install --dangerous "$${files[@]}"

install: $(SNAP_NAMES:%=install-%)

connect-speech-provider-espeak:
	# Connect the speech provider to orca
	sudo snap connect orca-spiel:speech-provider-espeak speech-provider-espeak:speech-provider

connect-speech-provider-piper:
	# Connect the speech provider to orca
	sudo snap connect orca-spiel:speech-provider-piper speech-provider-piper:speech-provider

connect: $(SPEECH_PROVIDER_NAMES:%=connect-%)

# Speak each locale's test phrase with every voice defined for that locale in voices.yaml.
speak-speech-provider-piper: $(PIPER_VOICES:%=speak-speech-provider-piper-voice-%)

# Speak a locale's test phrase with one specific voice (e.g. en_GB-alan-medium),
# installing the component providing that voice first, if it isn't installed
# already. Times the command and fails if it exits too quickly (<0.1s) to have
# actually spoken anything, which indicates a silent failure (e.g. bad voice
# metadata).
$(PIPER_VOICES:%=speak-speech-provider-piper-voice-%):
	@voice="$(subst speak-speech-provider-piper-voice-,,$@)"; \
	comp="voices-$$(printf '%s' "$$voice" | tr '[:upper:]' '[:lower:]' | tr '_' '-')"; \
	snap components speech-provider-piper 2>/dev/null | grep -q "^speech-provider-piper+$${comp}[[:space:]][[:space:]]*installed" || { \
		shopt -s nullglob; \
		comps=("$(SNAP_OUTPUT_DIR)"/speech-provider-piper+$${comp}_*.comp); \
		sudo snap install --dangerous "$${comps[@]}"; \
	}; \
	locale="$${voice%%-*}"; \
	locale="$${locale/_/-}"; \
	phrase="$$(yq -r --arg locale "$$locale" '.[$$locale].test_phrase' speech-provider-piper/voices.yaml)"; \
	start=$$(date +%s.%N); \
	set -x; \
	orca-spiel.spiel -v "$${voice}" "$$phrase"; \
	{ set +x; } 2>/dev/null; \
	elapsed=$$(echo "$$(date +%s.%N) - $$start" | bc); \
	if (( $$(echo "$$elapsed < 0.1" | bc -l) )); then \
		echo "speak-speech-provider-piper-voice-$${voice}: exited after only $${elapsed}s, too fast to have spoken anything" >&2; \
		exit 1; \
	fi

speak-speech-provider-espeak:
	# Speak a test phrase with the espeak speech provider
	orca-spiel.spiel -p org.espeak.Speech.Provider "Hello, world!"

speak: $(SPEECH_PROVIDER_NAMES:%=speak-%)

# Run the test script to verify that the snaps and their interfaces are working correctly.
# It runs inside one of the project's workshops: `workshop run silent test` (null-sink
# audio, used in CI) or `workshop run audible test` (host audio); see .workshop/.
test:
	./tests/test_snap_interfaces.sh
