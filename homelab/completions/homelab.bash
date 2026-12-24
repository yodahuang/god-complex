# Completions for the homelab command.
_homelab() {
  local cur commands addresses
  cur="${COMP_WORDS[COMP_CWORD]}"
  commands="plan apply import reservoir tv bump manifest help"

  if [ "${COMP_CWORD}" -eq 1 ]; then
    COMPREPLY=($(compgen -W "${commands}" -- "${cur}"))
    return
  fi

  case "${COMP_WORDS[1]}" in
    reservoir)
      if [ "${COMP_CWORD}" -eq 2 ]; then
        COMPREPLY=($(compgen -W "plan apply import help" -- "${cur}"))
      fi
      ;;
    tv)
      if [ "${COMP_CWORD}" -eq 3 ]; then
        COMPREPLY=($(compgen -W "status deploy install" -- "${cur}"))
      fi
      ;;
    bump)
      COMPREPLY=($(compgen -W "--dry-run" -- "${cur}"))
      ;;
    import)
      addresses="dsm_container_project.radarr dsm_event_task.tailscale_tun dsm_scheduled_task.tailscale_update unifi_client.reservation unifi_dns_record.local cloudflare_dns_record.public_wildcard"
      COMPREPLY=($(compgen -W "${addresses}" -- "${cur}"))
      ;;
  esac
}

complete -F _homelab homelab
