// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
// Names Kenshi's functions in Ghidra from a "RVA<TAB>Class::name" file made by tools/re/kenshi_re.py export.
// Run as a post-script of analyzeHeadless (argument: path to the file) or from the Script Manager.
//@category Kenshi
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import ghidra.program.model.symbol.SourceType;
import java.io.BufferedReader;
import java.io.FileReader;

public class ApplyKenshiNames extends GhidraScript {
    @Override
    protected void run() throws Exception {
        String path = getScriptArgs().length > 0 ? getScriptArgs()[0] : askFile("RVA<TAB>name file", "Open").getAbsolutePath();
        long base = currentProgram.getImageBase().getOffset();
        int named = 0, created = 0, missed = 0;
        try (BufferedReader in = new BufferedReader(new FileReader(path))) {
            String line;
            while ((line = in.readLine()) != null) {
                String[] parts = line.split("\t", 2);
                if (parts.length < 2) continue;
                Address address = toAddr(base + Long.parseLong(parts[0], 16));
                Function function = getFunctionAt(address);
                if (function == null) {
                    function = createFunction(address, null);
                    if (function != null) created++;
                }
                if (function == null) { missed++; continue; }
                try {
                    function.setName(parts[1].replace("::", "__").replaceAll("[^A-Za-z0-9_~]", "_"), SourceType.USER_DEFINED);
                    named++;
                } catch (Exception e) { missed++; }
            }
        }
        println("ApplyKenshiNames: named " + named + " functions (" + created + " created), " + missed + " skipped");
    }
}
