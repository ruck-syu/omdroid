import re
from pathlib import Path
from statistics import median

results = Path("/tmp/omdroid-r17")
for label in ("baseline", "baseline2", "mali", "software-final", "mali-fbo"):
    for workload in ("idle", "menu", "picker"):
        path = results / f"{label}-{workload}-top.txt"
        if not path.exists():
            continue
        processes = {}
        pattern = r"^\s*(\d+)\s+([0-9.]+)\s+(quickshell|Hyprland)\s*$"
        for pid, cpu, name in re.findall(pattern, path.read_text(), re.MULTILINE):
            key = f"{name}({pid})"
            processes.setdefault(key, []).append(float(cpu))
        print(label, workload, *(
            f"{process} {median(samples[1:]):g}% {samples[1:]}"
            if len(samples) == 11 else f"{process} incomplete with {len(samples)} samples"
            for process, samples in sorted(processes.items())
        ))
