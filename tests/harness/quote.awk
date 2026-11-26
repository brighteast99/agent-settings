# Prints standard input as one JSON string. Use with global/harness/lib/json.awk.
{ text = text (NR > 1 ? "\n" : "") $0 }
END { printf "%s", json_quote(text) }
