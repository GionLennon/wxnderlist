#!/usr/bin/env python3
"""Regenerates core/Sources/WxCore/AisleWords.swift from the server's word list.

    cd server && LC_ALL=en_US.UTF-8 OUT=/tmp/aisle_words.json mix run --no-start -e \
      'File.write!(System.get_env("OUT"), Jason.encode!(%{names: Wx.AisleWords.names(), heads: Wx.AisleWords.heads()}))'
    python3 tools/aisle_words_swift.py /tmp/aisle_words.json
"""
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
lit = lambda ws: "[" + ", ".join(json.dumps(w, ensure_ascii=False) for w in ws) + "]"
out = ['// Generated from the server\'s `Wx.AisleWords` (server/lib/wx/aisle_words.ex): do not edit here, change the',
       '// Elixir list and regenerate (tools/aisle_words_swift.py). Aisles are in the order the server walks them',
       '// (by name), which matters when a word is in two: the later one wins, on both sides.', '',
       'extension Aisles {', '    /// Whole names (Swiss and German, and English; an underscore is a space), by aisle.',
       '    static let names: [(aisle: String, words: [String])] = [']
out += [f'        ({json.dumps(a)}, {lit(w)}),' for a, w in d["names"].items()]
out += ['    ]', '', '    /// Heads of compounds ("Kaffeerahm" ends in "rahm"), by aisle.',
        '    static let heads: [(aisle: String, words: [String])] = [']
out += [f'        ({json.dumps(a)}, {lit(w)}),' for a, w in d["heads"].items()]
out += ['    ]', '}', '']
open("core/Sources/WxCore/AisleWords.swift", "w", encoding="utf-8").write("\n".join(out))
