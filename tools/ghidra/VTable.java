// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
// Lists virtual function slots of a class. Arguments: ClassName slotOffsetHex... (e.g. Building 58 228)
// Finds the label "<Class>::vftable" (Ghidra demangles it from the RTTI/vtable symbols).
//@category Kenshi
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import ghidra.program.model.symbol.Symbol;
import ghidra.program.model.symbol.SymbolIterator;

public class VTable extends GhidraScript {
    @Override
    protected void run() throws Exception {
        String[] a = getScriptArgs();
        SymbolIterator it = currentProgram.getSymbolTable().getAllSymbols(true);
        boolean any = false;
        while (it.hasNext()) {
            Symbol s = it.next();
            if (!s.getName().equals("vftable") || !s.getParentNamespace().getName(true).equals(a[0])) continue;
            any = true;
            println("// " + a[0] + "::vftable at " + s.getAddress());
            for (int i = 1; i < a.length; i++) {
                long off = Long.parseLong(a[i], 16);
                Address slot = s.getAddress().add(off);
                long target = currentProgram.getMemory().getLong(slot);
                Address t = toAddr(target);
                Function f = getFunctionAt(t);
                if (f != null) {
                    // follow incremental-link thunk
                    Function thunked = f.getThunkedFunction(true);
                    println(String.format("  +0x%x -> %s @ %s%s", off, f.getName(), f.getEntryPoint(),
                            thunked != null ? " (thunk to " + thunked.getName() + ")" : ""));
                } else println(String.format("  +0x%x -> %s (no function)", off, t));
            }
        }
        if (!any) println("// no symbol " + a[0] + "::vftable");
    }
}
