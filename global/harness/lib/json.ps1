# The PowerShell 5.1 JSON cmdlets can collapse differently cased keys.
# Keep an ordinal key map and retain original scalar tokens during a merge.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace AgentSettings {
    public sealed class JsonValue {
        public string Kind;
        public string Text;
        public string Raw;
        public readonly List<JsonValue> Items = new List<JsonValue>();
        public readonly List<string> Names = new List<string>();
        private readonly Dictionary<string, int> keys = new Dictionary<string, int>(StringComparer.Ordinal);

        public JsonValue(string kind) { Kind = kind; }

        public JsonValue Get(string name) {
            int index;
            return keys.TryGetValue(name, out index) ? Items[index] : null;
        }

        public void Set(string name, JsonValue node) {
            int index;
            if (keys.TryGetValue(name, out index)) { Items[index] = node; return; }
            keys.Add(name, Items.Count);
            Names.Add(name);
            Items.Add(node);
        }

        public static JsonValue String(string value) {
            return new JsonValue("string") { Text = value, Raw = Quote(value) };
        }

        public static string Quote(string value) {
            var outText = new StringBuilder("\"");
            foreach (char c in value) {
                if (c == '"' || c == '\\') outText.Append('\\').Append(c);
                else if (c < 32) outText.Append("\\u").Append(((int)c).ToString("x4"));
                else outText.Append(c);
            }
            return outText.Append('"').ToString();
        }

        public string Encode() {
            if (Kind != "object" && Kind != "array") return Raw;
            var outText = new StringBuilder(Kind == "object" ? "{" : "[");
            for (int i = 0; i < Items.Count; i++) {
                if (i > 0) outText.Append(',');
                if (Kind == "object") outText.Append(Quote(Names[i])).Append(':');
                outText.Append(Items[i].Encode());
            }
            return outText.Append(Kind == "object" ? '}' : ']').ToString();
        }

        public static bool Same(JsonValue a, JsonValue b) {
            if (a == null || b == null) return a == b;
            if (a.Kind != b.Kind || a.Items.Count != b.Items.Count) return false;
            if (a.Kind != "object" && a.Kind != "array") return a.Text == b.Text;
            for (int i = 0; i < a.Items.Count; i++) {
                if (!Same(a.Items[i], a.Kind == "object" ? b.Get(a.Names[i]) : b.Items[i])) return false;
            }
            return true;
        }
    }

    public sealed class JsonReader {
        static readonly Regex scalar = new Regex(@"\G(?:true|false|null|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?)");
        readonly string input;
        int pos;

        private JsonReader(string text) { input = text; }

        public static JsonValue Parse(string text) {
            var reader = new JsonReader(text);
            var root = reader.ReadValue(0);
            reader.Space();
            if (reader.pos != text.Length) reader.Fail("trailing data");
            return root;
        }

        private void Fail(string reason) { throw new FormatException("Invalid JSON at character " + pos + ": " + reason); }

        private void Space() {
            while (pos < input.Length && " \r\n\t".IndexOf(input[pos]) >= 0) pos++;
        }

        private bool Take(char c) {
            if (pos >= input.Length || input[pos] != c) return false;
            pos++;
            return true;
        }

        private int ReadHex() {
            int value;
            if (pos + 4 > input.Length ||
                !Int32.TryParse(input.Substring(pos, 4), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out value)) {
                Fail("invalid Unicode escape");
                return 0;
            }
            pos += 4;
            return value;
        }

        private string ReadString() {
            if (!Take('"')) Fail("expected string");
            var text = new StringBuilder();
            while (pos < input.Length) {
                char c = input[pos++];
                if (c == '"') return text.ToString();
                if (c < 32) Fail("invalid control character");
                if (c != '\\') { text.Append(c); continue; }
                if (pos == input.Length) Fail("unterminated escape");
                switch (input[pos++]) {
                    case '"': text.Append('"'); break;
                    case '\\': text.Append('\\'); break;
                    case '/': text.Append('/'); break;
                    case 'b': text.Append('\b'); break;
                    case 'f': text.Append('\f'); break;
                    case 'n': text.Append('\n'); break;
                    case 'r': text.Append('\r'); break;
                    case 't': text.Append('\t'); break;
                    case 'u':
                        int code = ReadHex();
                        if (code == 0) Fail("escaped NUL cannot be preserved");
                        if (code >= 55296 && code < 56320) {
                            if (!Take('\\') || !Take('u')) Fail("unpaired Unicode surrogate");
                            int tail = ReadHex();
                            if (tail < 56320 || tail >= 57344) Fail("unpaired Unicode surrogate");
                            text.Append((char)code).Append((char)tail);
                        } else {
                            if (code >= 56320 && code < 57344) Fail("unpaired Unicode surrogate");
                            text.Append((char)code);
                        }
                        break;
                    default: Fail("invalid escape"); break;
                }
            }
            Fail("unterminated string");
            return null;
        }

        private JsonValue ReadValue(int depth) {
            if (depth > 128) Fail("nesting limit exceeded");
            Space();
            if (pos >= input.Length) Fail("expected value");
            int start = pos;
            char c = input[pos];
            if (c == '{' || c == '[') {
                pos++;
                bool obj = c == '{';
                char end = obj ? '}' : ']';
                var container = new JsonValue(obj ? "object" : "array");
                Space();
                if (Take(end)) return container;
                while (true) {
                    Space();
                    if (obj) {
                        string name = ReadString();
                        if (container.Get(name) != null) Fail("duplicate object key");
                        Space();
                        if (!Take(':')) Fail("expected colon");
                        container.Set(name, ReadValue(depth + 1));
                    } else container.Items.Add(ReadValue(depth + 1));
                    Space();
                    if (Take(end)) return container;
                    if (!Take(',')) Fail("expected comma or closing delimiter");
                }
            }
            if (c == '"') {
                var text = ReadString();
                return new JsonValue("string") { Text = text, Raw = input.Substring(start, pos - start) };
            }
            var m = scalar.Match(input, pos);
            if (!m.Success) Fail("expected value");
            pos += m.Length;
            return new JsonValue((c == '-' || Char.IsDigit(c)) ? "number" : "literal") { Text = m.Value, Raw = m.Value };
        }
    }
}
'@
