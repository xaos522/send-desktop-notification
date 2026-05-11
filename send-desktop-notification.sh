#!/bin/bash

script=$(readlink -f "$0")
scriptname=${script##*/}
scriptpath=${script%/*}

warn (){
  if [[ $QUIET == "false" ]]; then
    echo "[WARNING]: $1" >&2
  fi
}

fail (){
  if [[ $QUIET == "false" ]]; then
    echo "[ERROR]: $1" >&2
  fi
  exit 1
}

# extended usage information
# runs when script is called with 'help' as argument
# exits 0
show_usage() {
	cat <<HERE;
$scriptname
Usage: $scriptname [-q] [-i icon] [-U urgency] [-u user] summary body

$scriptname sends a desktop notification message either to a specified user
or to a logged in user.

$scriptname comes with ABSOLUTELY NO WARRANTY.  This is free software,
and you are welcome to redistribute it under certain conditions.
See the GNU General Public License for details.

Options:
    -i icon          - Specify icon.
    -u user          - Specify the user to send the message to.
                       Optional.
                       When not specified the script will determine the user:
                       1. using loginctl to find an active GUI user
                       2. the 'w' command as fallback
    -U urgency       - Specify urgency.
                       Must be one of low|normal|critical.
    -q quiet         - Suppress non-fatal warnings.

Arguments:
    help             - Show this help message.
    message summary
    message body
HERE

	exit 0
}

parse_options () {
  typeset icon=""
  typeset -g USER=""
  typeset urgency="critical"
  typeset -g QUIET=false
  typeset -a -g NOTIFY_SEND_OPTIONS=()
  typeset -a warning_msgs=()
  if (( $# > 0 )); then               # If options provided then
    # 1. Handle Options
    while getopts ":i:u:U:q" opt; do  # Go through the options
      case $opt in
        i )
          icon=$OPTARG
          ;;

        u )
          USER="$OPTARG"
          ;;

        U )
          if [[ $OPTARG =~ low|normal|critical ]]; then
            urgency="$OPTARG"
          else
            warning_msgs+=( "invalid option -$opt argument $OPTARG" )
          fi
          ;;

       q )
         QUIET=true
         ;;

        ? ) # Invalid option
          fail "invalid option: -${OPTARG}"
          ;;

      esac
    done

    # Show WARNING messages.
    # Do it here, after all options have been parsed (QUIET in particular).
    # So that we can honour the QUIET option, if set.
    for msg in "${warning_msgs[@]}"; do
      warn "$msg"
    done
  fi

  if [[ -n "$icon" ]]; then
    NOTIFY_SEND_OPTIONS+=( -i $icon )
  fi

  if [[ -n "$urgency" ]]; then
    NOTIFY_SEND_OPTIONS+=( -u $urgency )
  fi

}

have_command() { command -v $1 >/dev/null; }

send_desktop_notification() {

  function get_active_gui_user() {
    typeset -n nr_gui_user=$1
    typeset -n nr_gui_user_id=$2
    typeset whereami="get_active_gui_user"

    # have loginctl?
    if ! have_command loginctl; then
      warn "${whereami}: command loginctl not found"
      return 1
    fi

    typeset -a LOGINCTL_USERS
    set +m
    shopt -s lastpipe
    loginctl --no-legend list-users 2>/dev/null | mapfile -t LOGINCTL_USERS
    rc=${PIPESTATUS[0]}
    [[ $rc -eq 0 ]] || {
      warn "${whereami}: loginctl rc=$rc"
      return $rc
    }
    typeset item
    typeset pattern="^[[:space:]]*([0-9]+)[[:space:]]*([^[:space:]]+)[[:space:]]+[^[:space:]]+[[:space:]]+([^[:space:]]+)[[:space:]]*$"
    for item in "${LOGINCTL_USERS[@]}"; do
      if [[ "$item" =~ $pattern ]]; then
        active="${BASH_REMATCH[3]}"
        nr_gui_user_id="${BASH_REMATCH[1]}"
        ( [[ "$active" != active ]] || [[ "$user_id" == 0 ]] ) && continue
        nr_gui_user="${BASH_REMATCH[2]}"
        break
      else
        warn "${whereami}: ($item) does not match pattern"
      fi
    done
  }

  function get_active_gui_user_fallback() {
    # Find the GUI user for X11 setup (usually the one logged into display :0)
    typeset -n nr_gui_user=$1
    typeset -n nr_gui_user_id=$2
    typeset whereami="get_active_gui_user_fallback"

    # have w?
    if ! have_command w >/dev/null; then
      warn "${whereami}: command w not found"
      return 1
    fi

    typeset -a W
    set +m
    shopt -s lastpipe
    w --no-header 2>/dev/null | mapfile -t W
    rc=${PIPESTATUS[0]}
    [[ $rc -eq 0 ]] || {
      warn "${whereami}: command w failed rc=$rc"
      return $rc
    }
    typeset item
    typeset pattern="^[[:space:]]*([^[:space:]]+).*$"
    for item in "${W[@]}"; do
      if [[ "$item" =~ $pattern ]]; then
        nr_gui_user="${BASH_REMATCH[1]}"
        [[ "$nr_gui_user" == root ]] && continue
        break
      else
        warn "${whereami}: ($item) does not match pattern"
      fi
    done
    nr_gui_user_id=""
    if [[ -n "$nr_gui_user" ]]; then
      # Get the user's ID to access their DBUS session
      nr_gui_user_id=$(id -u "$gui_user")
    fi
  }

  typeset whereami="send_desktop_notification"
  typeset summary="$1"
  typeset body="$2"
  typeset -i rc

  # have notify-send?
  if ! have_command notify-send; then
    fail "${whereami}: command notify-send not found"
    return 1
  fi

  typeset gui_user="$USER"
  typeset user_id=""

  if [[ -z "${gui_user}" ]]; then
    # Get user using 'loginctl'
    get_active_gui_user gui_user user_id

    # Fallback to 'w' command
    if [[ -z "${gui_user}" ]]; then
      get_active_gui_user_fallback gui_user user_id

    # Still no gui_user? Give up
    elif [[ -z "${gui_user}" ]]; then
      warn "${whereami}: failed to get gui_user."
      return 1
    fi
  fi

  if [[ -z "$user_id" ]]; then
    user_id="$(id -u $gui_user)"
  fi

  # Execute as the user, pointing to their specific D-Bus bus
  # This works for both X11 and Wayland
  sudo -u "$gui_user" \
       DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$user_id"/bus \
       notify-send "${NOTIFY_SEND_OPTIONS[@]}" "$summary" "$body"
} # End of send_desktop_notification

parse_options "$@"

# Handle Arguments
shift $((OPTIND -1))
if [[ $# -eq 0 ]]; then
  fail "Must specify at least one argument (help|summary|body)."
else
  SUMMARY="$1"
  shift 1
  if [[ $SUMMARY == "help" ]]; then
    show_usage
  elif [[ $# -gt 0 ]]; then
    BODY="$1"
    shift 1
  else
    warn "Missing argument."
  fi
fi
if [[ $# -gt 0 ]]; then
  warn "Ignoring excess arguments $@."
fi

send_desktop_notification  "$SUMMARY" "$BODY"

rc=$?
if [[ "$rc" -gt 0 ]]; then
  warn "$whereami: notify-send rc=$rc"
  return $rc
fi
