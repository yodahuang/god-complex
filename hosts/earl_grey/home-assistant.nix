{
  lib,
  pkgs,
  ...
}: let
  stateDir = "/var/lib/hass";
  inventory = import ../../homelab/inventory.nix;

  # The NAS's Shared folder, mounted read-only over NFS. HomeAudio holds
  # audio and shows up in Local Media as nas/.
  nasShared = "/mnt/nas-shared";

  # Pairing (HEOS, Apple TV) and the Local Calendar are config-flow-only and
  # live in .storage; everything else about scheduled audio is declared here.
  homepodIp = inventory.nodes.homepod.lan.desiredIPv4;
  speakers = {
    denon = {
      entity = "media_player.home_theater"; # AVR-X3700H via HEOS
      # The same receiver via denonavr: power, input and dB volume.
      avr = "media_player.home_theater_2";
      name = "Denon";
      icon = "mdi:audio-video";
      color = "blue";
    };
    homepod = {
      entity = "media_player.the_room_the_room"; # HomePod mini "The Room"
      name = "HomePod";
      icon = "mdi:speaker";
      color = "pink";
    };
  };

  # Recurring audio. `file` is relative to Local Media (${stateDir}/media);
  # files on the NAS are under nas/, e.g. nas/going-home.mp3.
  # `days` (mon..sun) defaults to every day.
  schedules = [
    {
      name = "Going Home";
      at = "22:00:00";
      speaker = "denon";
      file = "going-home.mp3";
      volume = 0.4;
    }
  ];

  allDays = ["mon" "tue" "wed" "thu" "fri" "sat" "sun"];
  calendar = "calendar.audio_schedule";

  # Matches HA's slugify for ASCII names, so entity IDs line up with aliases.
  slug = s:
    lib.concatStringsSep "_" (lib.filter (p: lib.isString p && p != "")
      (builtins.split "[^a-z0-9]+" (lib.toLower s)));
  scheduleAlias = s: "Scheduled audio: ${s.name}";
  scheduleEntity = s: "automation.${slug (scheduleAlias s)}";
  hhmm = at: lib.concatStringsSep ":" (lib.take 2 (lib.splitString ":" at));

  playData = s: {
    speaker = speakers.${s.speaker}.entity;
    inherit (s) file;
    volume = s.volume or 0.3;
  };

  scheduleAutomation = s: {
    id = "scheduled_audio_${slug s.name}";
    alias = scheduleAlias s;
    triggers = [
      {
        trigger = "time";
        inherit (s) at;
      }
    ];
    conditions = lib.optional (s ? days) {
      condition = "time";
      weekday = s.days;
    };
    actions = [
      {
        action = "script.play_audio";
        data = playData s;
      }
    ];
  };

  playAction = data: {
    action = "perform-action";
    perform_action = "script.play_audio";
    inherit data;
  };

  # --- Audio dashboard -------------------------------------------------------

  # "Paused", or "Denon · Weekdays · Next Mon 07:30". The next run is the
  # first matching weekday at the trigger time that is still ahead of now.
  scheduleSecondary = s: let
    days = s.days or allDays;
    dayLabel =
      if days == allDays
      then "Every day"
      else if days == ["mon" "tue" "wed" "thu" "fri"]
      then "Weekdays"
      else if days == ["sat" "sun"]
      then "Weekends"
      else lib.concatMapStringsSep " " (d: lib.toUpper (lib.substring 0 1 d) + lib.substring 1 2 d) days;
  in ''
    {%- if is_state('${scheduleEntity s}', 'off') -%}
    Paused · tap the icon to resume
    {%- else -%}
    {%- set ns = namespace(next=none) -%}
    {%- for i in range(8) -%}
    {%- set t = today_at('${hhmm s.at}') + timedelta(days=i) -%}
    {%- if ns.next is none and t > now() and t.strftime('%a') | lower in ${builtins.toJSON days} -%}
    {%- set ns.next = t -%}
    {%- endif -%}
    {%- endfor -%}
    ${speakers.${s.speaker}.name} · ${dayLabel} · ${toString (builtins.floor ((s.volume or 0.3) * 100 + 0.5))}% · Next {{ 'today' if ns.next.date() == now().date() else ns.next.strftime('%a') }} {{ ns.next.strftime('%H:%M') }}
    {%- endif -%}
  '';

  # Tap: details (last run, trace). Icon: pause/resume. Hold: play it now.
  scheduleCard = s: {
    type = "custom:mushroom-template-card";
    entity = scheduleEntity s;
    primary = "${s.name}  ·  ${hhmm s.at}";
    secondary = scheduleSecondary s;
    icon = "{{ 'mdi:alarm' if is_state(entity, 'on') else 'mdi:alarm-off' }}";
    color = "{{ 'green' if is_state(entity, 'on') else 'disabled' }}";
    badge_icon = speakers.${s.speaker}.icon;
    badge_color = speakers.${s.speaker}.color;
    multiline_secondary = true;
    tap_action.action = "more-info";
    icon_tap_action.action = "toggle";
    hold_action = playAction (playData s);
    grid_options.columns = "full";
  };

  speakerCard = sp: {
    type = "custom:mushroom-media-player-card";
    inherit (sp) entity name icon;
    use_media_info = true;
    show_volume_level = true;
    volume_controls = ["volume_set" "volume_mute"];
    media_controls = ["play_pause_stop"];
    collapsible_controls = false;
    fill_container = true;
    grid_options.columns = "full";
  };

  chip = icon: color: content: tap: {
    type = "template";
    inherit icon content;
    icon_color = color;
    tap_action = tap;
  };

  audioDashboard = (pkgs.formats.yaml {}).generate "audio-dashboard.yaml" {
    views = [
      {
        title = "Audio";
        path = "audio";
        type = "sections";
        max_columns = 3;
        header.card = {
          type = "markdown";
          text_only = true;
          content = ''
            # {{ 'Good morning' if now().hour < 12 else 'Good afternoon' if now().hour < 18 else 'Good evening' }}
          '';
        };
        sections = [
          {
            type = "grid";
            cards =
              [
                {
                  type = "custom:mushroom-chips-card";
                  alignment = "start";
                  chips = [
                    {
                      type = "weather";
                      entity = "weather.forecast_home";
                      show_conditions = true;
                      show_temperature = true;
                    }
                    (chip "mdi:calendar-clock" "purple" ''
                        {%- set e = states[ '${calendar}' ] -%}
                        {%- if e and e.attributes.start_time -%}
                        {{ e.attributes.message }} · {{ as_datetime(e.attributes.start_time).strftime('%a %H:%M') }}
                        {%- else -%}No events{%- endif -%}
                      '' {
                        action = "navigate";
                        navigation_path = "/calendar";
                      })
                  ];
                }
                {
                  type = "heading";
                  heading = "Speakers";
                  icon = "mdi:speaker-multiple";
                }
              ]
              ++ map speakerCard (lib.attrValues speakers);
          }
          {
            type = "grid";
            cards =
              [
                {
                  type = "heading";
                  heading = "Recurring";
                  icon = "mdi:repeat";
                }
              ]
              ++ map scheduleCard schedules
              ++ [
                {
                  type = "markdown";
                  text_only = true;
                  content = "<small>Tap for details · tap the icon to pause · hold to play now. Schedules are declared in Nix.</small>";
                  grid_options.columns = "full";
                }
              ];
          }
          {
            type = "grid";
            column_span = 2;
            cards = [
              {
                type = "heading";
                heading = "Calendar";
                icon = "mdi:calendar-month";
                badges = [
                  {
                    type = "entity";
                    entity = calendar;
                    show_state = false;
                    show_icon = true;
                    icon = "mdi:plus";
                    tap_action = {
                      action = "navigate";
                      navigation_path = "/calendar";
                    };
                  }
                ];
              }
              {
                type = "calendar";
                initial_view = "dayGridMonth";
                entities = [calendar];
                grid_options.columns = "full";
              }
              {
                type = "markdown";
                text_only = true;
                content = "<small>One-off events: the title picks the file (Going Home → going-home.mp3); put “homepod” in the location to play there instead of the Denon.</small>";
                grid_options.columns = "full";
              }
            ];
          }
        ];
      }
    ];
  };
in {
  # Fresh start, replacing the legacy (non-Nix) install on octo. Integrations
  # are paired at runtime via the web UI on :8123 (reverse-proxied by Caddy);
  # this only ships the Python deps they need.
  services.home-assistant = {
    enable = true;
    extraComponents = [
      # nixpkgs defaults (setting this list replaces them).
      "default_config"
      "met"
      "esphome"
      # Onboarding sets these up unasked; without their deps they crash on load.
      "radio_browser"
      "google_translate"
      # Fast compression for the HTTP server (warns at startup without it).
      "isal"
      # Scheduled audio on the Denon AVR-X3700H (denonavr for power/input/
      # volume, heos for play_media) and the HomePod mini (apple_tv, AirPlay
      # via pyatv); local_calendar holds one-off events.
      "denonavr"
      "heos"
      "apple_tv"
      "local_calendar"
      "androidtv_remote"
      # Discovered from the HomePod (a HomeKit device and Thread border
      # router); without their deps the discovery flows crash.
      "homekit_controller"
      "thread"
    ];
    # Only these resources are pinned in YAML; dashboards can still be storage.
    customLovelaceModules = [pkgs.home-assistant-custom-lovelace-modules.mushroom];
    config = {
      default_config = {};
      homeassistant = {
        # The Pi itself runs on UTC; schedules should follow local time.
        time_zone = "America/Los_Angeles";
        # Speakers fetch play_media files from HA itself, so the URL HA hands
        # them must be reachable on the LAN: Caddy, since HA binds localhost.
        internal_url = "https://home-assistant.int.yanda.rocks";
        external_url = "https://home-assistant.int.yanda.rocks";
        # Audio files for play_media, browsable as media-source://media_source/local/.
        # Only local paths here: HA enters recovery mode if a media dir is
        # missing at startup, so the NAS is reached through a symlink below.
        media_dirs.local = "${stateDir}/media";
      };
      # No `http:` here. Since 2026.10, HA imports YAML http settings into
      # .storage/http once, as a trial that reverts unless confirmed in the UI
      # within 5 minutes, and ignores the YAML after that. The live settings
      # (bind to 127.0.0.1/::1, trust Caddy on localhost as a proxy) were set
      # in that file by hand; change them from the HA UI, not here.

      lovelace.dashboards.scheduled-audio = {
        mode = "yaml";
        title = "Audio";
        icon = "mdi:speaker-multiple";
        show_in_sidebar = true;
        # HA joins this onto its config dir, so an absolute path is kept as is.
        filename = "${audioDashboard}";
      };

      # Keep automations editable in the UI alongside the declarative config.
      "automation ui" = "!include automations.yaml";

      # script.play_audio is the one entry point for scheduled audio, called
      # by the declared schedules, calendar events and the test buttons.
      "script nix".play_audio = {
        alias = "Play audio";
        mode = "parallel";
        fields = {
          speaker = {
            required = true;
            selector.entity.domain = "media_player";
          };
          file = {
            description = "File under Local Media, e.g. going-home.mp3 or nas/going-home.mp3";
            required = true;
            selector.text = {};
          };
          volume = {
            default = 0.3;
            selector.number = {
              min = 0;
              max = 1;
              step = 0.05;
            };
          };
        };
        sequence = [
          {
            # Snapshot the receiver before HEOS wakes it and takes it over.
            variables = {
              avr = speakers.denon.avr;
              is_denon = "{{ speaker == '${speakers.denon.entity}' }}";
              was_on = "{{ not is_state(avr, 'off') }}";
              prev_source = "{{ state_attr(avr, 'source') }}";
              prev_volume = "{{ state_attr(avr, 'volume_level') }}";
            };
          }
          # Volume first so a loud leftover setting never blasts the room.
          {
            action = "media_player.volume_set";
            target.entity_id = "{{ speaker }}";
            data.volume_level = "{{ volume | default(0.3) }}";
            continue_on_error = true;
          }
          {
            action = "media_player.play_media";
            target.entity_id = "{{ speaker }}";
            data = {
              media_content_id = "media-source://media_source/local/{{ file }}";
              media_content_type = "music";
            };
          }
          # Put the Denon back as it was: off if it was off, otherwise the
          # previous input and volume. Skipped if anyone takes over meanwhile.
          {
            "if" = "{{ is_denon }}";
            "then" = [
              {
                wait_template = "{{ is_state(speaker, 'playing') }}";
                timeout = "00:00:30";
                continue_on_timeout = false;
              }
              {variables.play_source = "{{ state_attr(avr, 'source') }}";}
              {
                wait_template = "{{ not is_state(speaker, 'playing') }}";
                timeout = "01:00:00";
              }
              {delay = "00:02:00";}
              {
                condition = "template";
                value_template = "{{ not is_state(speaker, 'playing') and state_attr(avr, 'source') == play_source }}";
              }
              {
                "if" = "{{ not was_on }}";
                "then" = [
                  {
                    action = "media_player.turn_off";
                    target.entity_id = "{{ avr }}";
                  }
                ];
                "else" = [
                  {
                    "if" = "{{ prev_source not in [none, play_source] }}";
                    "then" = [
                      {
                        action = "media_player.select_source";
                        target.entity_id = "{{ avr }}";
                        data.source = "{{ prev_source }}";
                      }
                    ];
                  }
                  {
                    "if" = "{{ prev_volume is not none }}";
                    "then" = [
                      {
                        action = "media_player.volume_set";
                        target.entity_id = "{{ avr }}";
                        data.volume_level = "{{ prev_volume }}";
                      }
                    ];
                  }
                ];
              }
            ];
          }
        ];
      };

      "automation nix" =
        map scheduleAutomation schedules
        ++ [
          # Calendar events on "Audio schedule" play the file named after the
          # event title ("Going Home" -> going-home.mp3). Location picks the
          # speaker: "homepod", otherwise the Denon.
          {
            id = "scheduled_audio_calendar";
            alias = "Play calendar audio";
            mode = "parallel";
            triggers = [
              {
                trigger = "calendar";
                event = "start";
                entity_id = calendar;
              }
            ];
            actions = [
              {
                action = "script.play_audio";
                data = {
                  file = "{{ trigger.calendar_event.summary | slugify(separator='-') }}.mp3";
                  speaker = "{{ '${speakers.homepod.entity}' if 'homepod' in (trigger.calendar_event.location or '') | lower else '${speakers.denon.entity}' }}";
                };
              }
            ];
          }
        ];
    };
  };

  # Mounted on first access and unmounted when idle, so a NAS outage never
  # blocks boot. The whole share is mounted because Synology refuses subfolder
  # mounts unless "allow access to subfolders" is set on the export. Needs an
  # NFS permission for this host on Shared in DSM (Control Panel -> Shared
  # Folder -> Shared -> Edit -> NFS Permissions).
  fileSystems.${nasShared} = {
    device = "${inventory.nodes.nas.lan.desiredIPv4}:/volume1/Shared";
    fsType = "nfs";
    options = [
      "ro"
      "noauto"
      "nofail"
      "x-systemd.automount"
      "x-systemd.idle-timeout=600"
      "x-systemd.mount-timeout=15"
    ];
  };

  # AirPlay 2 streaming (pyatv) makes the HomePod call back into this host on
  # random ports: UDP timing/control and a TCP event channel. Without this,
  # play_media fails with "no response to SETUP rtsp://...". Trust the HomePod
  # by its UniFi-reserved address from the inventory.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -s ${homepodIp} -j nixos-fw-accept
  '';

  systemd.tmpfiles.rules = [
    "d ${stateDir}/media 0755 hass hass -"
    "f ${stateDir}/automations.yaml 0644 hass hass - []"
    # Resolved only when a file is played or browsed, which also triggers the
    # automount; a NAS outage fails that play instead of HA's startup.
    "L+ ${stateDir}/media/nas - - - - ${nasShared}/HomeAudio"
  ];
}
