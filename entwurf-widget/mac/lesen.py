"""Inside lldb: names of the renderer's functions about movement, and the one that decides ("animationForReasons"), instruction by instruction."""
import lldb


def __lldb_init_module(debugger, _):
    target = debugger.GetSelectedTarget()
    out = open("/tmp/probe/out/lesen.txt", "w")
    for module in target.module_iter():
        name = module.GetFileSpec().GetFilename() or ""
        if not any(w in name for w in ("Chrono", "Widget", "ArchivedView")):
            continue
        out.write(f"== {name} {module.GetNumSymbols()} symbols\n")
        for symbol in module:
            words = symbol.GetName() or ""
            if "nimation" not in words:
                continue
            out.write(f"{symbol.GetStartAddress().GetLoadAddress(target):x} {words[:220]}\n")
            if "easons" in words and symbol.GetType() == lldb.eSymbolTypeCode and "outlined" not in words:
                for i in symbol.GetInstructions(target):
                    out.write(f"      {i.GetMnemonic(target)} {i.GetOperands(target)}  ; {i.GetComment(target)[:200]}\n")
    out.close()
