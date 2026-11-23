# Scan top-level TOML statements to locate exactly one managed key.
# Preserve all other records, including their CRLF and final newline state.
BEGIN { quote = ""; depth = 0; top = 1; sq = sprintf("%c", 39) }
function scan(record,    i,c,next3) {
    for (i=1; i<=length(record); i++) {
        c=substr(record,i,1)
        next3=substr(record,i,3)
        if (quote != "") {
            if (substr(quote,1,1) == "\"" && c == "\\") { i++; continue }
            if (length(quote) == 3 && next3 == quote) {
                i+=2
                while (substr(record,i+1,1) == c) i++
                quote=""
            } else if (length(quote) == 1 && c == quote) quote=""
            continue
        }
        if (c == "#") break
        if (c == "\"" || c == sq) {
            if (next3 == c c c) { quote=next3; i+=2 } else quote=c
        } else if (c == "[" || c == "{") {
            stack[++depth]=c
        } else if (c == "]" || c == "}") {
            if (!depth || (c == "]" ? stack[depth] != "[" : stack[depth] != "{")) bad=1
            else depth--
        }
    }
    if (length(quote)==1) bad=1
}
function emit(s, sep) { printf "%s%s", s, sep }
{
    records[NR]=$0
    line=$0
    sub(/\r$/, "", line)
    if (NR == 1) {
        if (line != $0) eol="\r"
        if (substr(line,1,3)==sprintf("%c%c%c",239,187,191)) bad=1
    }
    if (quote=="" && !depth) {
        if (line ~ /^[ \t]*\[/) {
            if (!first_table) first_table=NR
            top=0
            if (line ~ /^[ \t]*\[\[?[ \t]*["\047]?model_reasoning_effort(["\047]|[ \t]|\.|\])/) bad=1
        } else if (top && line ~ /^[ \t]*(model_reasoning_effort|"model_reasoning_effort"|\047model_reasoning_effort\047)[ \t]*[=.]/) {
            if (key || line !~ /^[ \t]*(model_reasoning_effort|"model_reasoning_effort"|\047model_reasoning_effort\047)[ \t]*=[ \t]*("[^"\\]*"|\047[^\047]*\047)[ \t]*(#.*)?$/) bad=1
            else {
                key=NR
                match(line, /=[ \t]*/)
                start=RSTART+RLENGTH
                rest=substr(line,start)
                q=substr(rest,1,1)
                finish=index(substr(rest,2),q)+1
                if (substr(rest,2,finish-2) != "high")
                    records[NR]=substr($0,1,start-1) "\"high\"" substr($0,start+finish)
            }
        } else if (top && line ~ /^[ \t]*"/ && line ~ /\\/ && line ~ /=/) {
            # An escaped top-level key needs full TOML key decoding.
            match(line, /^[ \t]*"([^"\\]|\\.)*"/)
            if (substr(line,RSTART,RLENGTH) ~ /\\/) bad=1
        }
    }
    scan(line)
}
END {
    if (bad || depth || quote!="") exit 2
    if (!inspect_only) {
        pos=first_table ? first_table : NR+1
        if (!key && pos==NR+1 && NR && !final_lf) records[NR]=records[NR] eol
        for (i=1; i<=NR; i++) {
            if (!key && i==pos) emit("model_reasoning_effort = \"high\"" eol,"\n")
            emit(records[i], (i<NR || final_lf || (!key && pos==NR+1)) ? "\n" : "")
        }
        if (!key && pos==NR+1) emit("model_reasoning_effort = \"high\"" eol,"\n")
    }
}
