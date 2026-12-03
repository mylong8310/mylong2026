require 'yaml'

# Only edits proxies, their main selector entries, and the retired HBO policy.
path, nodes_path = ARGV
raise 'Expected candidate and local node file' unless path && nodes_path
cfg = YAML.safe_load(File.read(path), aliases: true)
nodes = YAML.safe_load(File.read(nodes_path), aliases: true).fetch('proxies')
names = %w[SG-VLESS SG-SY2]
raise 'Unexpected self-hosted nodes' unless nodes.map { |n| n.fetch('name') }.sort == names.sort
raise 'Unsafe HY2 certificate configuration' unless nodes.any? { |n| n['name'] == 'SG-SY2' && n['fingerprint'].to_s.match?(/\A[0-9a-fA-F]{64}\z/) && n['skip-cert-verify'] != true }
cfg['proxies'] = cfg.fetch('proxies').reject { |n| names.include?(n['name']) } + nodes
cfg['proxy-groups'] = cfg.fetch('proxy-groups').reject { |g| g['name'] == 'HBO固定' }
main = cfg['proxy-groups'].find { |g| g['name'] == '顶级机场' }
raise 'Airport selector missing' unless main && main['type'] == 'select'
existing = main.fetch('proxies').reject { |n| n == 'HBO固定' || names.include?(n) }
leading_groups = existing.select { |n| ['自动选择', '故障转移'].include?(n) }
main['proxies'] = (leading_groups + names + (existing - leading_groups)).uniq
cfg['rules'] = cfg.fetch('rules').reject { |r| r.split(',').include?('HBO固定') }
cfg['proxy-groups'].each { |g| g['proxies'] = g['proxies'].reject { |p| p == 'HBO固定' } if g['proxies'] }
tmp = path + '.sg-merge.tmp'
raise 'Temporary path already exists' if File.exist?(tmp) || File.symlink?(tmp)
begin
  File.open(tmp, File::WRONLY | File::CREAT | File::EXCL, 0600) do |f|
    f.write(YAML.dump(cfg))
    f.flush
    f.fsync
  end
  File.rename(tmp, path)
ensure
  File.unlink(tmp) if File.exist?(tmp)
end
