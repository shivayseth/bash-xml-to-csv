#!/bin/bash

# Pure Bash/Awk XML to CSV Converter
# Usage: ./xml_to_csv.sh input.xml [output.csv]

set -euo pipefail

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "Usage: $0 <input.xml> [output.csv]" >&2
    exit 1
fi

INPUT_FILE="$1"
OUTPUT_FILE="${2:-}"

if [ ! -f "$INPUT_FILE" ]; then
    echo "Error: Input file '$INPUT_FILE' not found" >&2
    exit 1
fi

{
    tr -d '\r' < "$INPUT_FILE"
} | awk '
BEGIN {
    root_found = 0
    in_record = 0
    in_multiline = 0
    tag_name = ""
    tag_value = ""
    record_count = 0
    field_count = 0
}

# Skip XML declaration, comments, empty lines
/^<\?xml/ || /^<!--/ || /^[[:space:]]*$/ { next }

# Find root element
!root_found && /^[[:space:]]*<[^\/\?!][^>]*>[[:space:]]*$/ {
    root_found = 1
    next
}

# Find record start
root_found && !in_record && /^[[:space:]]*<[^\/\?!][^>]*>[[:space:]]*$/ && !/<[^>]*\/>/ {
    line = $0
    gsub(/^[[:space:]]*</, "", line)
    gsub(/>[[:space:]]*$/, "", line)
    record_tag = line
    in_record = 1
    delete current
    next
}

in_record {
    # Complete tag: <tag>value</tag>
    if (!in_multiline && /<[^\/][^>]*>[^<]+<\/[^>]*>/) {
        line = $0
        gsub(/^[[:space:]]+/, "", line)
        tag = line
        sub(/</, "", tag)
        sub(/>.*$/, "", tag)
        value = line
        sub(/^[^>]*>/, "", value)
        sub(/<\/[^>]*>.*$/, "", value)
        current[tag] = value
        if (record_count == 0 && !(tag in field_seen)) {
            field_seen[tag] = 1
            fields[field_count++] = tag
        }
        next
    }
    
    # Self-closing: <tag/>
    if (!in_multiline && /<[[:space:]]*[^\/][^>]+\/>/) {
        line = $0
        gsub(/^[[:space:]]+/, "", line)
        tag = line
        sub(/</, "", tag)
        sub(/\/.*$/, "", tag)
        sub(/[[:space:]].*$/, "", tag)
        current[tag] = ""
        if (record_count == 0 && !(tag in field_seen)) {
            field_seen[tag] = 1
            fields[field_count++] = tag
        }
        next
    }
    
    # Empty: <tag></tag>
    if (!in_multiline && /<[^\/][^>]+><\/[^>]+>/) {
        line = $0
        gsub(/^[[:space:]]+/, "", line)
        tag = line
        sub(/</, "", tag)
        sub(/>.*$/, "", tag)
        current[tag] = ""
        if (record_count == 0 && !(tag in field_seen)) {
            field_seen[tag] = 1
            fields[field_count++] = tag
        }
        next
    }
    
    # Opening tag (multiline start)
    if (!in_multiline && /<[^\/\?!][^>]+>/ && !/<\/[^>]*>/ && !/<[^>]*\/>/) {
        line = $0
        gsub(/^[[:space:]]+/, "", line)
        tag_name = line
        sub(/</, "", tag_name)
        sub(/>.*$/, "", tag_name)
        sub(/[[:space:]].*$/, "", tag_name)
        tag_value = line
        sub(/^[^>]*>/, "", tag_value)
        gsub(/^[[:space:]]+/, "", tag_value)
        gsub(/[[:space:]]+$/, "", tag_value)
        in_multiline = 1
        next
    }
    
    # Content while in multiline (not a closing tag for our field)
    if (in_multiline) {
        # Check if this is the closing tag for current field
        if ($0 ~ "</" tag_name ">") {
            line = $0
            # Extract any content before closing tag
            if (line !~ /^[[:space:]]*<\//) {
                content = line
                sub(/<\/.*$/, "", content)
                gsub(/^[[:space:]]+/, "", content)
                gsub(/[[:space:]]+$/, "", content)
                if (content != "") {
                    if (tag_value != "") tag_value = tag_value " " content
                    else tag_value = content
                }
            }
            # Normalize and store
            gsub(/[[:space:]]+/, " ", tag_value)
            gsub(/^[[:space:]]+/, "", tag_value)
            gsub(/[[:space:]]+$/, "", tag_value)
            current[tag_name] = tag_value
            if (record_count == 0 && !(tag_name in field_seen)) {
                field_seen[tag_name] = 1
                fields[field_count++] = tag_name
            }
            in_multiline = 0
            tag_name = ""
            tag_value = ""
            next
        } else {
            # Collect content line
            line = $0
            gsub(/^[[:space:]]+/, "", line)
            gsub(/[[:space:]]+$/, "", line)
            if (tag_value != "" && line != "") tag_value = tag_value " " line
            else if (line != "") tag_value = line
            next
        }
    }
    
    # Record closing tag
    if (/^[[:space:]]*<\//) {
        line = $0
        gsub(/^[[:space:]]+/, "", line)
        sub(/^<\//, "", line)
        sub(/>.*$/, "", line)
        if (line == record_tag) {
            # Output header
            if (record_count == 0) {
                for (i = 0; i < field_count; i++) {
                    printf "%s", fields[i]
                    if (i < field_count - 1) printf ","
                }
                printf "\n"
            }
            # Output data
            for (i = 0; i < field_count; i++) {
                value = current[fields[i]]
                if (value == "") value = ""
                gsub(/"/, "\"\"", value)
                printf "\"%s\"", value
                if (i < field_count - 1) printf ","
            }
            printf "\n"
            record_count++
            in_record = 0
            delete current
        }
        next
    }
}

END {
    if (record_count == 0) {
        print "Error: No records processed" > "/dev/stderr"
        exit 1
    }
}
' > "${OUTPUT_FILE:-/dev/stdout}"

exit_code=$?

if [ $exit_code -eq 0 ] && [ -n "$OUTPUT_FILE" ]; then
    echo "Conversion successful: $OUTPUT_FILE"
fi

exit $exit_code