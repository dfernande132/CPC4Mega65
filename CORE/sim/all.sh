#!/bin/bash
# primero el banco sin mutar (debe seguir pasando con el detector nuevo), luego las 3 mutaciones afectadas
bash /mnt/e/CPC4MEGA65/core-m5/CORE/sim/run_sim.sh > /mnt/e/CPC4MEGA65/core-m5/CORE/sim/full_report.txt 2>&1
ONLY="m3 m7 m12" bash /mnt/e/CPC4MEGA65/core-m5/CORE/sim/mutate.sh > /mnt/e/CPC4MEGA65/core-m5/CORE/sim/mutate_report.txt 2>&1