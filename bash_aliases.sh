#-------------------------------------------------------------------------------
alias ssh='ssh -Y'
alias c='clear'
alias tkdiff='tkdiff -w -B'
alias diff='diff -b'
alias b='cd -'
# `ls` is a function in utils/bash_modern_tools.sh -- eza's size+icon grid, with
# ls flags translated. An alias here would win over it: aliases expand at parse
# time, and this file is sourced AFTER bash_functions.sh.
alias cp='\cp -f'
alias mv='\mv -f'
alias rm='\rm -f'
alias pkill='\pkill -f'
alias top='\top -u $USER -d 1'
# h(): promoted to a function in utils/bash_utils.sh (does two things:
# pulls sibling-shell additions via `history -n`, then prints the tail).
alias k='kill -9 %1'
alias ping='ping -c 4'
alias grep='grep --color=auto'
alias mkdir='\mkdir -pv'
alias wget='wget -c'
alias trim="sed -e 's/^[[:space:]]*//g' -e 's/[[:space:]]*\$//g'"
alias speedtest='curl -s https://raw.githubusercontent.com/sivel/speedtest-cli/master/speedtest.py | python3 -'
alias ipup="ifconfig $(ip -br addr show 2> /dev/null | grep UP|awk '{print $1}')"
alias upip="echo $(hostname -I 2> /dev/null | awk '{print $1}')"
alias macip="echo $(ifconfig ppp0 2> /dev/null | grep inet | awk '{print $2}')"
# `..` `...` `....` ... and `cd.. N` live in utils/bash_cd_func.sh, generated
# next to cd_up so the climbing logic has a single home. `..3`..`..6` were
# dropped: `cd.. 3` does the same thing with no gap at 1-2 and no ceiling.
# `tree` is a function in utils/bash_modern_tools.sh -- same -L 4 and ignores as
# this alias had, but drawn by eza when it is installed. An alias here would win
# over it: aliases expand at parse time, and this file is sourced AFTER
# bash_functions.sh.
