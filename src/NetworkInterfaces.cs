// SPDX-FileCopyrightText: © 2023-2026 YorVeX, https://github.com/YorVeX
// SPDX-License-Identifier: MIT

using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;

namespace xObsBeam;

/// <summary>
/// This class globally provides a cached list of network interfaces available in the system that is constantly updated in the background
/// based on NetworkInformation.NetworkAvailabilityChanged and NetworkInformation.NetworkAddressChanged events.
/// The main motivation of having this is that NetworkInterface.GetAllNetworkInterfaces() calls are rather slow (250 ms or even a lot more), but the results are needed quickly,
/// and on the other hand the list of network interfaces is not expected to change often.
/// </summary>
public static partial class NetworkInterfaces
{

  internal readonly record struct InterfaceAddress(IPAddress Address, string Id, int Index, bool Multicast);

  static readonly Lock _refreshLock = new();
  static volatile NetworkInterface[] _networkInterfaces = [];
  static volatile InterfaceAddress[] _addresses = [];
  public static NetworkInterface[] AllNetworkInterfaces => _networkInterfaces;
  internal static InterfaceAddress[] Addresses => _addresses;
  internal static event Action? Changed;

  static NetworkInterfaces()
  {
    UpdateNetworkInterfaces();
    NetworkChange.NetworkAvailabilityChanged += OnNetworkChanged;
    NetworkChange.NetworkAddressChanged += OnNetworkChanged;
  }

  private static void OnNetworkChanged(object? sender, EventArgs e)
  {
    UpdateNetworkInterfaces();
  }

  internal static void StopMonitoring()
  {
    NetworkChange.NetworkAvailabilityChanged -= OnNetworkChanged;
    NetworkChange.NetworkAddressChanged -= OnNetworkChanged;
  }

  public static void UpdateNetworkInterfaces()
  {
    lock (_refreshLock)
    {
      var addresses = new List<InterfaceAddress>();
      try
      {
        var interfaces = NetworkInterface.GetAllNetworkInterfaces();
        foreach (var adapter in interfaces)
        {
          if (adapter.OperationalStatus != OperationalStatus.Up || !adapter.Supports(NetworkInterfaceComponent.IPv4))
            continue;
          try
          {
            var properties = adapter.GetIPProperties();
            var index = properties.GetIPv4Properties().Index;
            var loopback = adapter.NetworkInterfaceType == NetworkInterfaceType.Loopback;
            string identifier = loopback ? "localhost" : adapter.GetPhysicalAddress().ToString();
            if (string.IsNullOrEmpty(identifier))
              identifier = adapter.Name;
            string id = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(Encoding.UTF8.GetBytes(identifier)));
            foreach (var ip in properties.UnicastAddresses)
            {
              if (ip.Address.AddressFamily == AddressFamily.InterNetwork && !ip.Address.Equals(IPAddress.Any))
                addresses.Add(new InterfaceAddress(ip.Address, id, index, !loopback && adapter.SupportsMulticast));
            }
          }
          catch (Exception ex) when (ex is NetworkInformationException or PlatformNotSupportedException)
          {
            Module.Log($"Cannot read interface {adapter.Name}: {ex.Message}", ObsLogLevel.Warning);
          }
        }
        _networkInterfaces = interfaces;
        _addresses = [.. addresses];
      }
      catch (NetworkInformationException ex)
      {
        Module.Log($"Cannot enumerate network interfaces: {ex.Message}", ObsLogLevel.Warning);
        return;
      }
    }
    Changed?.Invoke();
  }

  // source: https://regex101.com/r/JCLOZL/15
  [GeneratedRegex(@"\b(127\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)|0?10\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)|172\.0?1[6-9]\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)|172\.0?2[0-9]\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)|172\.0?3[01]\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)|192\.168\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)|169\.254\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)|::1|[fF][cCdD][0-9a-fA-F]{2}(?:[:][0-9a-fA-F]{0,4}){0,7}|[fF][eE][89aAbB][0-9a-fA-F](?:[:][0-9a-fA-F]{0,4}){0,7})(?:\/([789]|1?[0-9]{2}))?\b")]
  private static partial Regex RegexLocalAddress();

  public static bool IsLocalAddress(IPAddress address)
  {
    return (IPAddress.IsLoopback(address) || RegexLocalAddress().IsMatch(address.ToString()));
  }
}
