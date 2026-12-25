# One definition of an .info entry: KEY="value", where the value may continue over
# lines with a trailing backslash. Continuations are held as written - the backslash
# and the newline go when the value is asked for, which is what the shell does, so
# what comes back is the value rather than its first line.
#
#   -v get=KEY      print that entry's value; nothing if the file has no such entry
#   -v rewrite=1    print the file with the entries named in $INFO_FRAGMENT replaced
#                   in place; exit 3 if one of them is not in the file
#
# An entry counts only when its line begins KEY=" and ends with a closing quote, so an
# unquoted or space-padded line is not an entry at all - reading it as an empty value
# is how a broken .info gets mistaken for an absent key.

# Fold one line into arr, keeping continuation lines with the entry they belong to.
# Returns the key when an entry is complete and its value closed on that line - an
# unquoted or space-padded line never completes, so it never becomes an entry.
function take(line, arr,    key, block) {
    if (open != "") {
        block = buffer "\n" line
        if (line ~ /\\$/) {
            buffer = block
            return ""
        }
        key = open
        open = ""
        buffer = ""
        if (block ~ /"$/)
            arr[key] = block
        return (key in arr) ? key : ""
    }
    if (match(line, /^[A-Za-z0-9_]+="/)) {
        key = substr(line, 1, RLENGTH - 2)   # the match includes ="
        if (line ~ /\\$/) {
            open = key
            buffer = line
            return ""
        }
        if (line ~ /"$/) {
            arr[key] = line
            return key
        }
    }
    return ""
}

# The value inside an entry: drop KEY=" and the closing quote, then the backslash and
# newline of each continuation, leaving the whitespace around them alone.
function value(entry) {
    sub(/^[A-Za-z0-9_]+="/, "", entry)
    sub(/"$/, "", entry)
    gsub(/\\\n/, "", entry)
    return entry
}

BEGIN {
    # `exit` here would skip the input, which is the whole job of the get mode.
    if (rewrite) {
        open = ""
        fragments = split(ENVIRON["INFO_FRAGMENT"], lines, "\n")
        for (i = 1; i <= fragments; i++) {
            key = take(lines[i], fragment)
            if (key != "")
                wanted[++wanted_count] = key
        }
    }
}

{
    key = take($0, entry)
    if (key != "")
        order[++entries] = key
}

END {
    if (!rewrite) {
        if (get in entry)
            print value(entry[get])
        exit
    }

    for (i = 1; i <= entries; i++) {
        key = order[i]
        print (key in fragment) ? fragment[key] : entry[key]
    }
    for (i = 1; i <= wanted_count; i++)
        if (!(wanted[i] in entry)) {
            print "missing in .info: " wanted[i] > "/dev/stderr"
            exit 3
        }
}
