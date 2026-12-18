#!/bin/bash
# gpu-compare.sh - compare two gpu-check.sh reports and show
# what changed. Only reads the two files.
# Usage: ./gpu-compare.sh OLD-report.txt NEW-report.txt
#   e.g. ./gpu-compare.sh ~/baseline/*-check-1217-1309.txt \
#                         ~/baseline/*-morning-1218-0800.txt
# Lines marked * changed.

[ $# -eq 2 ] && [ -r "$1" ] && [ -r "$2" ] || {
  echo "Usage: $0 OLD-report.txt NEW-report.txt"
  echo "Reports in ~/baseline:"; ls -1t ~/baseline/*.txt 2>/dev/null | head
  exit 1
}

awk '
FNR==1 { f++; hdr[f]=$0 }
/^Booted:/ { boot[f]=$2" "$3 }
/card err .* host err / {           # slot addr speed GT/s xW card err C host err H
  k=$1" "$2; if (!(k in seen)) { seen[k]=1; s[++n]=k }
  link[f,k]=$3"x"substr($5,2); card[f,k]=$8; host[f,k]=$11 }
/^Total: / { tot[f]=$2 }
/ gpu .* mem .* fan / {             # last of the 3 reads wins
  k=$1" "$2; if (!(k in tseen)) { tseen[k]=1; t[++m]=k }
  temp[f,k]=$4" "$6" "$8 }
END {
  print "OLD: " hdr[1] "   (booted " boot[1] ")"
  print "NEW: " hdr[2] "   (booted " boot[2] ")"
  if (boot[1]!=boot[2]) print "NOTE: rebooted in between, so error counts started over."
  print ""
  printf "  %-30s %-23s %-15s %s\n", "SLOT  CARD-PORT", "LINK old -> new", "CARD ERR", "HOST ERR"
  for (i=1;i<=n;i++) { k=s[i]
    l=link[1,k]" -> "link[2,k]; c=card[1,k]" -> "card[2,k]; h=host[1,k]" -> "host[2,k]
    x=(link[1,k]!=link[2,k] || card[1,k]!=card[2,k] || host[1,k]!=host[2,k]) ? "*" : " "
    printf "%s %-30s %-23s %-15s %s\n", x, k, l, c, h }
  print ""
  x=(tot[1]!=tot[2]) ? "*" : " "
  printf "%s Kernel log errors since boot: %s -> %s\n", x, tot[1], tot[2]
  print ""
  printf "  %-30s %-22s %s\n", "SLOT  GPU", "OLD gpu mem fan", "NEW gpu mem fan"
  for (i=1;i<=m;i++) { k=t[i]
    x=(temp[1,k]!=temp[2,k]) ? "*" : " "
    printf "%s %-30s %-22s %s\n", x, k, temp[1,k], temp[2,k] }
}' "$1" "$2"
