local user_dirs="${XDG_CONFIG_HOME:-~/.config}/user-dirs.dirs"

if [[ -f "$user_dirs" ]]
then source "$user_dirs"
fi

