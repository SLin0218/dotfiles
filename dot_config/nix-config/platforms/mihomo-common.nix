{ ... }:
let
  jmssub = import ./jmssub.nix;
in
{
  mkSettings = {

    proxy-providers = {
      JMS = {
        url = "https://jmssub.net/members/getsub.php?service=${jmssub.service}&id=${jmssub.id}";
        type = "http";
        proxy = "DIRECT";
        # 2 小时更新一次
        interval = 7200;
        health-check = {
          enable = true;
          url = "https://www.gstatic.com/generate_204";
          interval = 300;
        };
        override = {
          proxy-name = [
            {
              pattern = ".*c10s(\\d{0,3}).*";
              target = "jms-$1";
            }
          ];
        };
      };
    };

    tproxy-port = 9898;
    tun = {
      enable = false;
      stack = "mixed";
      dns-hijack = [ "any:53" ];
      auto-route = true;
      auto-redirect = true;
      auto-detect-interface = true;
    };
    mixed-port = 7890;
    bind-address = "*";
    mode = "rule";
    log-level = "info";
    geox-url = {
      geoip = "https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.dat";
      geosite = "https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geosite.dat";
      mmdb = "https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.metadb";
    };
    geo-auto-update = true;
    geo-update-interval = 24;

    external-controller = "127.0.0.1:9090";
    external-ui = "ui";
    external-ui-url = "https://github.com/MetaCubeX/metacubexd/archive/refs/heads/gh-pages.zip";

    ipv6 = false;

    # 性能优化
    unified-delay = true;
    tcp-concurrent = true;
    profile = {
      store-selected = true;
      store-fake-ip = true;
    };

    proxies = [ ];

    dns = {
      cache-algorithm = "arc";
      enable = true;
      listen = "127.0.0.1:1053";
      enhanced-mode = "fake-ip";
      fake-ip-range = "198.18.0.1/16";
      fake-ip-filter = [
        "*.lan"
        "*.localdomain"
        "*.example"
        "*.invalid"
        "*.localhost"
        "*.test"
        "*.local"
        "+.container"
        "*.home.arpa"
        "+.msftconnecttest.com"
        "+.msftncsi.com"
        # NTP 时间同步与 WebRTC/STUN 避免 fake-ip 影响
        "+.pool.ntp.org"
        "time.*.com"
        "time.*.gov"
        "time.*.edu.cn"
        "time.*.apple.com"
        "+.stun.*.*"
        "+.stun.*.*.*"
      ];

      default-nameserver = [
        "223.5.5.5"
        "114.114.114.114"
      ];
      proxy-server-nameserver = [
        "https://dns.alidns.com/dns-query"
        "https://doh.pub/dns-query"
      ];
      nameserver = [
        "https://dns.alidns.com/dns-query"
        "https://doh.pub/dns-query"
      ];
      fallback = [
        "https://1.1.1.1/dns-query#PROXY"
        "https://8.8.8.8/dns-query#PROXY"
        "tls://dns.google#PROXY"
      ];
      fallback-filter = {
        geoip = true;
        geoip-code = "CN";
        ipcidr = [ "240.0.0.0/4" ];
      };
      nameserver-policy = {
        "jmssub.net" = [
          "https://dns.alidns.com/dns-query"
          "https://doh.pub/dns-query"
        ];
        "geosite:cn" = [
          "https://dns.alidns.com/dns-query"
          "https://doh.pub/dns-query"
        ];
        "geosite:gfw,geolocation-!cn" = [
          "https://1.1.1.1/dns-query#PROXY"
          "https://8.8.8.8/dns-query#PROXY"
        ];
        # 本地容器域名解析
        "+.container" = [
          "127.0.0.1:2053"
        ];
      };
    };

    sniffer = {
      enable = true;
      sniff = {
        HTTP = {
          ports = [
            "80"
            "8080-8880"
          ];
          override-destination = true;
        };
        TLS = {
          ports = [
            443
            8443
          ];
        };
        QUIC = {
          ports = [
            443
            8443
          ];
        };
      };
      skip-domain = [
        "Mijia Cloud"
        "dlg.io.mi.com"
      ];
    };

    rules = [
      "DOMAIN-SUFFIX,localhost,DIRECT"
      "DOMAIN-SUFFIX,container,DIRECT"
      "IP-CIDR,127.0.0.0/8,DIRECT,no-resolve"
      "IP-CIDR,172.16.0.0/12,DIRECT,no-resolve"
      "IP-CIDR,192.168.0.0/16,DIRECT,no-resolve"
      "IP-CIDR,10.0.0.0/8,DIRECT,no-resolve"

      # 广告拦截白名单（如遇误杀可在此添加 DOMAIN / DOMAIN-SUFFIX,example.com,DIRECT 或 PROXY）

      # 广告与隐私追踪拦截（可在面板 ADBLOCK 策略组中切换 REJECT / REJECT-DROP / PASS / DIRECT）
      "RULE-SET,awavenue-ads,ADBLOCK"
      "RULE-SET,anti-ad,ADBLOCK"
      "GEOSITE,category-ads-all,ADBLOCK"

      "GEOSITE,CN,DIRECT"
      "GEOSITE,geolocation-!cn,PROXY"
      "GEOIP,CN,DIRECT"
      "MATCH,PROXY"
    ];

    rule-providers = {
      # 秋风广告规则（轻量高精准，专注国内外 App 开屏广告与广告 SDK）
      awavenue-ads = {
        type = "http";
        behavior = "domain";
        format = "mrs";
        url = "https://fastly.jsdelivr.net/gh/TG-Twilight/AWAvenue-Ads-Rule@main/Filters/AWAvenue-Ads-Rule-Clash.mrs";
        path = "./ruleset/awavenue-ads.mrs";
        interval = 86400;
      };
      # anti-AD（高命中率中文+国际广告与隐私追踪过滤，二进制 mrs 低内存占用）
      anti-ad = {
        type = "http";
        behavior = "domain";
        format = "mrs";
        url = "https://fastly.jsdelivr.net/gh/privacy-protection-tools/anti-ad.github.io@master/docs/mihomo.mrs";
        path = "./ruleset/anti-ad.mrs";
        interval = 86400;
      };
    };

    proxy-groups = [
      {
        name = "AUTO";
        type = "url-test";
        use = [ "JMS" ];
        url = "https://www.gstatic.com/generate_204";
        interval = 300;
        tolerance = 50;
        lazy = true;
      }
      {
        name = "PROXY";
        type = "select";
        proxies = [ "AUTO" ];
        use = [ "JMS" ];
      }
      {
        name = "ADBLOCK";
        type = "select";
        proxies = [
          "REJECT"
          "REJECT-DROP"
          "PASS"
          "DIRECT"
        ];
      }
    ];
  };
}
