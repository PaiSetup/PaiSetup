#!/bin/sh

trash_dir=$HOME/.local/share/Trash

echo "Trash directory: $trash_dir"
du -sh "$trash_dir" | sed "s/^/    /g"
echo
echo "1. Open trash directory"
echo "2. Cleanup trash"

while true; do
    printf "Select an option: "
    read -r answer
    if [ "$answer" = 1 ]; then
        echo "Opening $trash_dir in $FILE_MANAGER"
        setsid -f $FILE_MANAGER "$trash_dir" >/dev/null 2>&1
        break
    fi
    if [ "$answer" = 2 ]; then
        printf "\nBefore:\n"
        du -sh "$trash_dir" | sed "s/^/    /g"

        printf "\nCleaning\n"
        sudo rm -rf "$trash_dir/files/"
        sudo rm -rf "$trash_dir/info/"

        printf "\nAfter:\n"
        du -sh "$trash_dir" | sed "s/^/    /g"

        printf "\nDONE!\nPress enter to close this window...\n"
        read -r _
        break
    fi
done
