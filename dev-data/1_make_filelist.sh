# Start with a real filelist and select N datafiles from it

N=100
DEV_RUN_NAME="DEV-100"

OUTD="dat"
mkdir -p $OUTD


FILELIST="/storage1/fs1/m.wyczalkowski/Active/ProjectStorage/Analysis/FSAudit/dinglab.20260713-dev/work/28/825c73d55a25961471ada0c8c5e0f2/filelist.tsv.gz"

OUT="$OUTD/$DEV_RUN_NAME.filelist.tsv"
rm -f $OUT
printf "file_name\tfile_size\towner_name\ttime_access\ttime_mod\n" > $OUT

>&2 echo Reading: $FILELIST
>&2 echo Writing: $OUT

# sample only from first 1M lines
zcat $FILELIST | head -n 1000000 | shuf -n $N >> $OUT
#zcat $FILELIST | shuf -n $N >> $OUT

gzip -vf $OUT

echo Written to $OUT
