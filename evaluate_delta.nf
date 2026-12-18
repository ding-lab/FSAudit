process stat_filesystem {
    label 'dailybox'
    input:
    val vol_path

    output:
    path "rawstat.tsv.gz"

    script:
    """
    stat_fs.sh -o rawstat.tsv.gz ${vol_path}
    """
}

process make_filelist {
    label 'python3'
    input:
    path rawstat
    path primary_list
    path past_md5_fl

    output:
    path "filelistA.tsv.gz"

    script:
    """
    # -s: rdcw_swap.  Converts leading /rdcw to /storage1 to account for ris weirdness.  Typically necessary on compute1

    make_filelist.py -s -M ${past_md5_fl} -p ${primary_list} ${rawstat} | gzip > filelistA.tsv.gz
    """
}

process make_dirlist {
    label 'dailybox'
    input:
    path rawstat

    output:
    path "dirlist.tsv.gz"

    script:
    """
    make_dirlist.sh $rawstat
    """
}

process parse_dirs {
    label 'python3himem'
    publishDir "./results"

    input:
    path dirlist
    path filelist

    output:
    path "dirmap3.tsv.gz", emit: dirmap_all
    path "ownerlist.tsv", emit: ownerlist
    path "dirmap3-*.tsv.gz", emit: dirmap_user

    script:
    """
    make_dir_map_tree.py -u -U ownerlist.tsv -e ${dirlist} -f ${filelist} -o dirmap3.tsv.gz -R storage1
    """
}

process parse_dirs_delta {
    label 'python3himem'
    publishDir "./results"

    input:
    path dirlist
    path filelist
    path dirlist_past
    path filelist_past

    output:
    path "dirmap3-delta.tsv.gz", emit: delta_dirmap_all
    path "ownerlist.tsv", emit: delta_ownerlist
    path "dirmap3-delta-*.tsv.gz", emit: delta_dirmap_user

    shell:
    '''
    make_dir_map_tree.py -u -U ownerlist.tsv -e !{dirlist} -f !{filelist} -o dirmap3-delta.tsv.gz -R storage1 -F !{filelist_past} -E !{dirlist_past}
    '''
}

process evaluate_md5_parallel {
    label 'dailybox'
    input:
    path filelist
    val N_parallel

    output:
    path "md5-raw.txt"

    // testing to make sure file exists before writing
    // making sure that md5sum doesn't report error even if file does not exist (in case it was deleted after worklist created)
    shell:
    '''
    zcat !{filelist} | awk 'BEGIN{FS="\\t";OFS="\\t"}{if ($6 ~ /large/ && $5 == "." && system("test -f " $1) == 0) print}' > md5-worklist.tsv

    cat md5-worklist.tsv | cut -f 1 | xargs -I "{}" -n 1 -P !{N_parallel} sh -c "md5sum {} || true" > md5-raw.txt
    '''
}

process update_filelist {
    label 'python3'
    publishDir './results'
    input:
    path md5raw
    path filelistA

    output:
    path "filelist.tsv.gz", emit: filelist
    path "filelist-md5.tsv.gz", emit: filelist_md5

    shell:
    '''
    update_filelist.py -m !{md5raw} !{filelistA} | gzip > filelist.tsv.gz

    # for convenience / speed, retaining a list of all files with MD5
    zcat filelist.tsv.gz | awk 'BEGIN{FS="\t";OFS="\t"}{if ($5 != ".") print}' | gzip > filelist-md5.tsv.gz
    '''
}

process make_dirtree_delta {
    label 'dirtree'
    publishDir './results'
    input:
    path dirmap3 
    val lim

    output:
    path "dirmap3-delta.html"

    shell:
    '''
    zcat !{dirmap3} | awk 'BEGIN{FS="\t"; OFS="\t"}{if ( ( ($2 < 0) ? -$2 : $2) > !{lim}) print $3}' | /usr/local/bundle/bin/dirtree -o dirmap3-delta.html
    '''

}


process make_dirtree_delta_user {
    label 'dirtree'
    publishDir './results/dirtree-user'
    input:
    path dirmap3_user // - this should have all those files
    path ownerlist 
    val lim

    output:
    path "dirmap3-delta-*.html"

    // Next make dirtree per user, showing all directories with >10Gb owned by that user
    shell:
    '''
    while read L; do
        U=$(echo "$L" | cut -f 1)
        if [ $U == "owner_name" ]; then
            continue
        fi

        DAT="dirmap3-$U.tsv.gz" # just gonna assume that's what this is calld

        zcat $DAT | awk 'BEGIN{FS="\t"; OFS="\t"}{if ($2 > !{lim}) print $3}' | /usr/local/bundle/bin/dirtree -o dirmap3-delta-$U.html
    done < !{ownerlist}
    '''

}


workflow {
    // Timepoint A is 20260527
    dirlistA = Channel.fromPath(params.dirlistA)
    filelistA = Channel.fromPath(params.filelistA)
    
    // Timepoint B is 20261028
    dirlistB = Channel.fromPath(params.dirlistB)
    filelistB = Channel.fromPath(params.filelistB)

    // For delta dir, the earlier timepoint is listed second
    parse_dirs_delta(dirlistB, filelistB, dirlistA, filelistA)

    make_dirtree_delta(parse_dirs_delta.out.delta_dirmap_all, params.dm3_all_lim)


    make_dirtree_user(parse_dirs.out.dirmap_user.collect(), parse_dirs.out.ownerlist, params.dm3_all_lim)

}


