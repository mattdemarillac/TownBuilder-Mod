// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
// Prints decompiled C for functions. Arguments: hex RVAs or function names (as set by ApplyKenshiNames).
// Run: analyzeHeadless <projects> Kenshi -process Kenshi_x64.exe -noanalysis -scriptPath tools/ghidra -postScript Decompile.java 998190 AI__findSomethingToBuild
//@category Kenshi
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.DecompInterface;
import ghidra.app.decompiler.DecompileResults;
import ghidra.program.model.listing.Function;
import ghidra.program.model.address.Address;

public class Decompile extends GhidraScript {
    @Override
    protected void run() throws Exception {
        DecompInterface ifc = new DecompInterface();
        ifc.openProgram(currentProgram);
        long base = currentProgram.getImageBase().getOffset();
        for (String arg : getScriptArgs()) {
            Function f = null;
            if (arg.matches("[0-9a-fA-F]+")) {
                Address a = toAddr(base + Long.parseLong(arg, 16));
                f = getFunctionContaining(a);
            } else {
                for (Function g : currentProgram.getFunctionManager().getFunctions(true))
                    if (g.getName().equals(arg)) { f = g; break; }
            }
            if (f == null) { println("// " + arg + ": not found"); continue; }
            DecompileResults r = ifc.decompileFunction(f, 120, monitor);
            println("// ===== " + f.getName() + " @ " + f.getEntryPoint());
            println(r.decompileCompleted() ? r.getDecompiledFunction().getC() : "// decompile failed: " + r.getErrorMessage());
        }
    }
}
