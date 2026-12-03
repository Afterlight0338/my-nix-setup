# iPad -> Linux screen mirroring via AirPlay. Run `uxplay -p` (-p pins the ports below).
{ pkgs, ... }:

{
  environment.systemPackages = [ pkgs.uxplay ];

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    settings.publish = {
      disable-publishing = false;
      disable-user-service-publishing = false;
    };
  };

  networking.firewall = {
    allowedTCPPorts = [ 7000 7001 7100 ];
    allowedUDPPorts = [ 5353 6000 6001 7011 ];
  };
}
