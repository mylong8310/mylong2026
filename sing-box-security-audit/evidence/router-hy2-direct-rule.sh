# BEGIN sb-node-hy2-direct-8443
# Keep this node's HY2 transport out of the existing OpenClash TUN.
if nft list chain inet fw4 openclash_mangle >/dev/null 2>&1; then
  if ! nft list chain inet fw4 openclash_mangle | grep -Fq 'sb-node-hy2-direct-8443'; then
    nft -f - <<'SB_NODE_NFT'
insert rule inet fw4 openclash_mangle ip daddr 18.136.52.0 udp dport 8443 counter return comment "sb-node-hy2-direct-8443"
SB_NODE_NFT
  fi
fi
# END sb-node-hy2-direct-8443
