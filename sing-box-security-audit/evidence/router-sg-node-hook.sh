#!/bin/sh
CONFIG_FILE=$1
# Local self-hosted node merge; airport subscription remains the existing source.
case "$CONFIG_FILE" in
  */顶级机场.yaml)
    ruby /etc/openclash/custom/sg-nodes-merge.rb "$CONFIG_FILE" /etc/openclash/custom/sg-nodes.yaml || exit 1
    ;;
esac

exit 0
