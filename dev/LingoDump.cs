using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

// Reads the compiled scripts of a Director 8.5 file (.dxr, .cxt) and lists them as readable instructions.
// Read only: the file is never changed.
public class LingoDump
{
    public class Handler { public string Name, Text; public int Script, FileOffset, Length; public List<string> Calls = new List<string>(); }
    public List<Handler> Handlers = new List<Handler>();
    public List<string> Problems = new List<string>();
    public List<string> Names = new List<string>();

    byte[] b; int at;   // at = start of the current chunk's data
    static readonly Encoding Enc = Encoding.GetEncoding(1250);
    int U1(int o) { return b[at + o]; }
    int U2(int o) { return b[at + o] << 8 | b[at + o + 1]; }
    int S2(int o) { return (short)U2(o); }
    int I4(int o) { return b[at + o] << 24 | b[at + o + 1] << 16 | b[at + o + 2] << 8 | b[at + o + 3]; }
    string Name(int id) { return id >= 0 && id < Names.Count ? Names[id] : "name#" + id; }

    static readonly Dictionary<int, string> Ops = new Dictionary<int, string> {
        {1,"return"},{3,"push 0"},{4,"*"},{5,"+"},{6,"-"},{7,"/"},{8,"mod"},{9,"negate"},{10,"&"},{11,"&&"},{12,"<"},{13,"<="},{14,"<>"},{15,"="},
        {16,">"},{17,">="},{18,"and"},{19,"or"},{20,"not"},{21,"contains"},{22,"starts"},{23,"chunk"},{27,"field"},{28,"tell"},{29,"endtell"},
        {30,"list"},{31,"proplist"},{33,"swap"},
        {0x41,"push"},{0x42,"args(noret)"},{0x43,"args"},{0x44,"const"},{0x45,"symbol"},{0x46,"varref"},{0x48,"global"},{0x49,"global"},{0x4a,"prop"},
        {0x4b,"param"},{0x4c,"local"},{0x4e,"set global"},{0x4f,"set global"},{0x50,"set prop"},{0x51,"set param"},{0x52,"set local"},{0x53,"jump"},
        {0x54,"loop back"},{0x55,"jump if false"},{0x56,"CALL own"},{0x57,"CALL"},{0x58,"CALL obj4"},{0x59,"put"},{0x5c,"get"},{0x5d,"set"},
        {0x5f,"the"},{0x60,"set the"},{0x61,"."},{0x62,"set ."},{0x63,"tell call"},{0x64,"peek"},{0x65,"pop"},{0x66,"the builtin"},{0x67,"CALL method"},
        {0x6e,"push"},{0x6f,"push"},{0x70,"."},{0x71,"float"},{0x72,"toplevel"},{0x73,"new"} };

    public LingoDump(string path)
    {
        b = File.ReadAllBytes(path);
        var scripts = new List<int>();
        for (int i = 12; i + 100 < b.Length; i++)
        {
            string tag = b[i + 3] == 'L' ? Encoding.ASCII.GetString(b, i, 4) : "";
            if (tag != "rcsL" && tag != "manL") continue;
            int len = BitConverter.ToInt32(b, i + 4);
            at = i + 8;
            if (len < 20 || at + (long)len > b.Length || I4(8) > len + 16 || I4(8) < 16 || I4(8) != I4(12)) continue;
            if (tag == "rcsL") { scripts.Add(at); i += 7 + len; continue; }
            int o = U2(16), n = U2(18);
            if (n < Names.Count) continue;
            Names.Clear();
            for (int k = 0; k < n && at + o < b.Length; k++) { int l = U1(o); Names.Add(Enc.GetString(b, at + o + 1, l)); o += l + 1; }
        }
        for (int s = 0; s < scripts.Count; s++) { at = scripts[s]; try { Script(s); } catch (Exception e) { Problems.Add("script " + s + " at " + at + ": " + e.Message + e.StackTrace); } }
    }

    void Script(int number)
    {
        int count = U2(72), offset = I4(74), literals = U2(78), literalAt = I4(80), data = I4(88);
        var own = new List<string>();
        for (int i = 0; i < count; i++) own.Add(Name(S2(offset + i * 46)));
        for (int i = 0; i < count; i++)
        {
            int r = offset + i * 46, length = I4(r + 4), code = I4(r + 8), args = U2(r + 12), argAt = I4(r + 14), locals = U2(r + 18), localAt = I4(r + 20);
            var h = new Handler { Name = own[i], Script = number, FileOffset = at + code, Length = length };
            var t = new StringBuilder("on " + h.Name);
            for (int k = 0; k < args; k++) t.Append(k == 0 ? " " : ", ").Append(Name(S2(argAt + k * 2)));
            t.Append("   -- script " + number + ", file offset " + (at + code) + "\n");
            for (int p = code; p < code + length; )
            {
                int start = p, raw = U1(p++), op = raw < 0x40 ? raw : 0x40 + raw % 0x40, v = 0;
                if (raw >= 0xC0) { v = I4(p); p += 4; }
                else if (raw >= 0x80) { v = op == 0x6e || op == 0x41 ? S2(p) : U2(p); p += 2; }
                else if (raw >= 0x40) { v = op == 0x41 ? (sbyte)U1(p) : U1(p); p++; }
                string a = raw < 0x40 ? "" : v.ToString();
                switch (op)
                {
                    case 0x45: a = "#" + Name(v); break;
                    case 0x48: case 0x49: case 0x4a: case 0x4e: case 0x4f: case 0x50: case 0x5f: case 0x60: case 0x61: case 0x62: case 0x66: case 0x70: case 0x72: case 0x73:
                        a = Name(v); break;
                    case 0x57: case 0x58: case 0x63: case 0x67: a = Name(v); h.Calls.Add((op == 0x67 ? "." : "") + a); break;
                    case 0x56: a = v >= 0 && v < own.Count ? own[v] : a; h.Calls.Add("own " + a); break;
                    case 0x4b: case 0x51: a = v < args ? Name(S2(argAt + v * 2)) : "param " + v; break;
                    case 0x4c: case 0x52: a = v < locals ? Name(S2(localAt + v * 2)) : "local " + v; break;
                    case 0x44: a = Literal(v, literals, literalAt, data); break;
                    case 0x53: case 0x55: a = "-> " + (start - code + v); break;
                    case 0x54: a = "-> " + (start - code - v); break;
                }
                string name;
                if (!Ops.TryGetValue(op, out name)) name = "op" + op.ToString("x2");
                t.Append("  " + (start - code).ToString().PadLeft(4) + "  " + name + " " + a + "\n");
            }
            h.Text = t.ToString();
            Handlers.Add(h);
        }
    }

    string Literal(int i, int count, int table, int data)
    {
        if (i >= count) return "literal " + i;
        int type = I4(table + i * 8), o = I4(table + i * 8 + 4);
        if (type == 4) return o.ToString();
        if (type != 1) return "literal type " + type;
        int l = I4(data + o);
        return "\"" + Enc.GetString(b, at + data + o + 4, Math.Max(0, l - 1)) + "\"";
    }
}
