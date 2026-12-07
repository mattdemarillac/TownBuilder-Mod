# Ghidra

Decompile Kenshi's own code with the real function names.

1. Install Ghidra (12.2 needs a full JDK 25, not just the JRE; set `JAVA_HOME`, and `GHIDRA_MAXMEM=8G` or analysis runs out of heap) and make a names file:
   `python3 tools/re/kenshi_re.py export > kenshi_names.tsv`
2. Import and analyse the game (long, run it once):
   `analyzeHeadless <projects dir> Kenshi -import RE_Kenshi/Kenshi_x64.exe -scriptPath tools/ghidra -postScript ApplyKenshiNames.java kenshi_names.tsv`
3. Decompile headless: `analyzeHeadless <projects dir> Kenshi -process Kenshi_x64.exe -noanalysis -scriptPath tools/ghidra -postScript Decompile.java <hex RVA or name>...`
   `VTable.java Class 58 228 ...` prints virtual slots of a class. Or open the project in Ghidra (`ghidraRun`).

`ApplyKenshiNames.java` labels every function the address table knows about (about 8,000), so the decompiler shows
`AI__findSomethingToBuild` instead of `FUN_140998190`.
