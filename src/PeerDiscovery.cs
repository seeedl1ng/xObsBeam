// SPDX-FileCopyrightText: © 2023-2026 YorVeX, https://github.com/YorVeX
// SPDX-License-Identifier: MIT

/*
  Peer Discovery regression testing:
  - named pipes from remote systems are not listed
  - named pipes from the same system are listed
  - sockets from remote systems are listed
  - sockets from the same system are listed
  - sockets on localhost from remote systems are not listed
  - if a service is only provided on a specific interface, only the service on this interface is listed (for same system and remote systems)
  - sockets are redetected from interface ID when the IP address changed
  - sockets are redetected from interface ID when the port changed
  - no duplicates are listed
  - receiver on system with multiple interfaces discovers all services
  - sender on system with multiple interfaces announces all services
*/

using System.Net;
using System.Net.Sockets;
using System.Text;

namespace xObsBeam;

public partial class PeerDiscovery
{

#if WINDOWS
  const int UdpConnectionReset = -1744830452;
#endif

  public enum ConnectionTypes
  {
    Pipe,
    Socket,
  }

  public struct Peer : IComparable<Peer>
  {
    public string InterfaceId;
    public string Identifier;
    public Beam.SenderTypes SenderType;
    public string SenderVersionString;
    public ConnectionTypes ConnectionType;
    public string IP;
    public int Port;

    public string SocketUniqueIdentifier => !IsEmpty ? $"{Identifier}{StringSeparator}{InterfaceId}" : "";

    public string SocketListItemName => !IsEmpty ? $"{Identifier} [{SenderType}] / {IP}:{Port}" : "";

    public string PipeListItemName => !IsEmpty ? $"{Identifier} [{SenderType}]" : "";

    public string SocketListItemValue => !IsEmpty ? $"{Identifier}{StringSeparator}{InterfaceId}{StringSeparator}{SenderType}{StringSeparator}{IP}:{Port}" : "";

    public string PipeListItemValue => !IsEmpty ? $"{Identifier}{StringSeparator}{SenderType}" : "";

    public static Peer FromListItemValue(string listItem)
    {
      var peer = new Peer();
      var items = listItem.Split(StringSeparator, StringSplitOptions.TrimEntries);
      if (items.Length is not 2 and not 4)
        throw new ArgumentException("Invalid list item string.");
      if (items.Length == 2) // Pipe peer
      {
        peer.ConnectionType = ConnectionTypes.Pipe;
        peer.Identifier = items[0];
        peer.InterfaceId = ConnectionTypes.Pipe.ToString();
        peer.SenderType = Enum.Parse<Beam.SenderTypes>(items[1]);
        peer.IP = "127.0.0.1";
        peer.Port = 0;
        return peer;
      }
      // Socket peer
      peer.ConnectionType = ConnectionTypes.Socket;
      peer.Identifier = items[0];
      peer.InterfaceId = items[1];
      peer.SenderType = Enum.Parse<Beam.SenderTypes>(items[2]);
      var ipPort = items[3].Split(':');
      peer.IP = ipPort[0];
      peer.Port = int.Parse(ipPort[1]);
      return peer;
    }

    public string ToMulticastString(string interfaceId, string ipAddress)
    {
      return MulticastPrefix + StringSeparator + "Service" + StringSeparator + Module.ModuleVersionString + StringSeparator + interfaceId + StringSeparator + ipAddress + StringSeparator + Port + StringSeparator + SenderType + StringSeparator + ConnectionType + StringSeparator + Identifier.Replace(StringSeparator, StringSeparatorReplacement);
    }

    public static Peer FromMulticastString(string multicastString)
    {
      var peerStrings = multicastString.Split(StringSeparator, StringSplitOptions.TrimEntries);
      if (peerStrings.Length != 9 || peerStrings[0] != MulticastPrefix || peerStrings[1] != "Service")
        throw new ArgumentException("Invalid multicast string.");
      return new Peer
      {
        SenderVersionString = peerStrings[2],
        InterfaceId = peerStrings[3],
        IP = peerStrings[4],
        Port = Convert.ToInt32(peerStrings[5]),
        SenderType = Enum.Parse<Beam.SenderTypes>(peerStrings[6]),
        ConnectionType = Enum.Parse<ConnectionTypes>(peerStrings[7]),
        Identifier = peerStrings[8]
      };
    }

    public override bool Equals(object? obj)
    {
      return obj is Peer peer &&
             InterfaceId == peer.InterfaceId &&
             Identifier == peer.Identifier &&
             SenderType == peer.SenderType &&
             SenderVersionString == peer.SenderVersionString &&
             ConnectionType == peer.ConnectionType &&
             IP == peer.IP &&
             Port == peer.Port;
    }

    public bool IsEmpty => string.IsNullOrEmpty(Identifier);

    public override int GetHashCode()
    {
      HashCode hash = new();
      hash.Add(InterfaceId);
      hash.Add(Identifier);
      hash.Add(SenderType);
      hash.Add(SenderVersionString);
      hash.Add(ConnectionType);
      hash.Add(IP);
      hash.Add(Port);
      return hash.ToHashCode();
    }

    public int CompareTo(Peer other)
    {
      if (ConnectionType != other.ConnectionType)
        return ConnectionType.CompareTo(other.ConnectionType);
      int order = string.CompareOrdinal(SocketListItemName, other.SocketListItemName);
      return order != 0 ? order : string.CompareOrdinal(InterfaceId, other.InterfaceId);
    }

    public static bool operator ==(Peer left, Peer right)
    {
      return left.Equals(right);
    }

    public static bool operator !=(Peer left, Peer right)
    {
      return !(left == right);
    }
  }

  const string MulticastPrefix = "BeamDiscovery";
  const string MulticastGroupAddress = "224.0.0.79";
  const int MulticastPort = 13639;
  const int MulticastTtl = 2;
  public const string StringSeparator = "｜";
  public const string StringSeparatorReplacement = "|";

  static readonly IPAddress _group = IPAddress.Parse(MulticastGroupAddress);
  static readonly byte[] _query = Encoding.UTF8.GetBytes(MulticastPrefix + StringSeparator + "Discover");
  static readonly Lock _serverLock = new();
  static readonly Dictionary<PeerDiscovery, Peer> _services = [];
  static CancellationTokenSource? _listenerCancellation;
  static Task _listener = Task.CompletedTask;
  static bool _stopping;

  public void StartServer(IPAddress serviceAddress, int servicePort, Beam.SenderTypes serviceType, string serviceIdentifier)
  {
    Register(new Peer
    {
      IP = serviceAddress.ToString(),
      Port = servicePort,
      SenderType = serviceType,
      ConnectionType = ConnectionTypes.Socket,
      Identifier = serviceIdentifier
    });
  }

  public void StartServer(Beam.SenderTypes serviceType, string serviceIdentifier)
  {
    Register(new Peer
    {
      IP = IPAddress.Loopback.ToString(),
      SenderType = serviceType,
      ConnectionType = ConnectionTypes.Pipe,
      Identifier = serviceIdentifier
    });
  }

  private void Register(Peer service)
  {
    lock (_serverLock)
    {
      if (_stopping)
        return;
      if (_services.Count == 0)
        NetworkInterfaces.Changed += RestartListener;
      _services[this] = service;
      if (_listenerCancellation == null)
        RestartListener();
    }
  }

  public void StopServer()
  {
    lock (_serverLock)
    {
      if (!_services.Remove(this) || _services.Count != 0)
        return;
      NetworkInterfaces.Changed -= RestartListener;
      RestartListener();
    }
  }

  private static void RestartListener()
  {
    lock (_serverLock)
    {
      if (_listenerCancellation == null && _services.Count == 0)
        return;
      var previous = _listener;
      var cancellation = _listenerCancellation;
      cancellation?.Cancel();
      var next = _listenerCancellation = _services.Count == 0 ? null : new CancellationTokenSource();
      // Only one socket owns the discovery port during interface changes.
      _listener = Task.Run(async () =>
      {
        await previous;
        cancellation?.Dispose();
        if (next != null)
          await ListenAsync(next.Token);
      });
    }
  }

  internal static void Shutdown()
  {
    Task listener;
    lock (_serverLock)
    {
      _stopping = true;
      NetworkInterfaces.Changed -= RestartListener;
      _services.Clear();
      RestartListener();
      listener = _listener;
    }
    NetworkInterfaces.StopMonitoring();
    listener.GetAwaiter().GetResult();
  }

  private static void ConfigureSocket(Socket socket)
  {
#if WINDOWS
    // Late UDP replies can trigger ICMP port-unreachable notifications.
    socket.IOControl((IOControlCode)UdpConnectionReset, new byte[4], null);
#endif
  }

  private static async Task ListenAsync(CancellationToken token)
  {
    int backoff = 500;
    while (!token.IsCancellationRequested)
    {
      try
      {
        using var server = new UdpClient(AddressFamily.InterNetwork);
        ConfigureSocket(server.Client);
        server.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
        server.Client.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.PacketInformation, true);
        server.Client.Bind(new IPEndPoint(IPAddress.Any, MulticastPort));
        var addresses = NetworkInterfaces.Addresses;
        var pending = addresses.Where(a => a.Multicast).DistinctBy(a => a.Index).ToList();
        var buffer = new byte[256];
        var remote = new IPEndPoint(IPAddress.Any, 0);
        while (!token.IsCancellationRequested)
        {
          foreach (var adapter in pending.ToArray())
          {
            try
            {
              server.JoinMulticastGroup(_group, adapter.Address);
              pending.Remove(adapter);
              Module.Log($"Peer discovery joined {_group} on {adapter.Address}.", ObsLogLevel.Debug);
            }
            catch (SocketException ex)
            {
              Module.Log($"Peer discovery join on {adapter.Address}: {ex.SocketErrorCode} ({ex.Message})", ObsLogLevel.Warning);
            }
          }
          using var retry = CancellationTokenSource.CreateLinkedTokenSource(token);
          if (pending.Count > 0)
            retry.CancelAfter(30000);
          try
          {
            while (!retry.IsCancellationRequested)
            {
              var packet = await server.Client.ReceiveMessageFromAsync(buffer.AsMemory(), SocketFlags.None, remote, retry.Token);
              backoff = 500;
              if (buffer.AsSpan(0, packet.ReceivedBytes).SequenceEqual(_query))
                Reply(server, (IPEndPoint)packet.RemoteEndPoint, packet.PacketInformation, addresses);
            }
          }
          catch (OperationCanceledException) when (retry.IsCancellationRequested) { }
        }
      }
      catch (Exception ex)
      {
        if (token.IsCancellationRequested)
          return;
        var error = ex is SocketException socketError ? socketError.SocketErrorCode.ToString() : ex.GetType().Name;
        Module.Log($"Peer discovery listener on UDP {MulticastPort}: {error} ({ex.Message}), retry in {backoff} ms.", ObsLogLevel.Warning);
        try { await Task.Delay(backoff, token); } catch (OperationCanceledException) { return; }
        backoff = Math.Min(30000, backoff * 2);
      }
    }
  }

  private static void Reply(UdpClient server, IPEndPoint remote, IPPacketInformation packet, NetworkInterfaces.InterfaceAddress[] addresses)
  {
    bool local = IPAddress.IsLoopback(remote.Address) && IPAddress.IsLoopback(packet.Address);
    Peer[] services;
    lock (_serverLock)
      services = [.. _services.Values];
    foreach (var adapter in addresses)
    {
      // LAN requests only see services reachable on the incoming interface.
      if (!local && (IPAddress.IsLoopback(adapter.Address) ||
          (packet.Address.Equals(_group) ? packet.Interface != adapter.Index : !packet.Address.Equals(adapter.Address))))
        continue;
      foreach (var service in services)
      {
        if (service.IP != IPAddress.Any.ToString() && service.IP != adapter.Address.ToString())
          continue;
        var response = Encoding.UTF8.GetBytes(service.ToMulticastString(adapter.Id, adapter.Address.ToString()));
        try
        {
          server.Send(response, response.Length, remote);
        }
        catch (SocketException ex)
        {
          Module.Log($"Peer discovery reply to {remote}: {ex.SocketErrorCode} ({ex.Message})", ObsLogLevel.Warning);
        }
      }
    }
  }

  internal static async Task<Peer[]> DiscoverAsync(IPAddress? fallback, CancellationToken token)
  {
    var peers = new HashSet<Peer>();
    for (int attempt = 0; attempt < 2; attempt++)
    {
      if (attempt > 0)
        await Task.Delay(Random.Shared.Next(35, 85), token);
      token.ThrowIfCancellationRequested();
      var requests = new List<Task<HashSet<Peer>>> { QueryAsync(IPAddress.Loopback, IPAddress.Loopback, token) };
      foreach (var adapter in NetworkInterfaces.Addresses.Where(a => a.Multicast).DistinctBy(a => a.Index))
        requests.Add(QueryAsync(adapter.Address, _group, token));
      if (attempt > 0 && fallback != null && IsUnicast(fallback) && !IPAddress.IsLoopback(fallback))
        requests.Add(QueryAsync(IPAddress.Any, fallback, token));
      foreach (var result in await Task.WhenAll(requests))
        peers.UnionWith(result);
    }
    token.ThrowIfCancellationRequested();
    return [.. peers.Order().ThenBy(p => p.SenderVersionString, StringComparer.Ordinal)];
  }

  private static bool IsUnicast(IPAddress address)
  {
    return address.AddressFamily == AddressFamily.InterNetwork && address.GetAddressBytes()[0] is > 0 and < 224;
  }

  private static async Task<HashSet<Peer>> QueryAsync(IPAddress local, IPAddress destination, CancellationToken token)
  {
    var peers = new HashSet<Peer>();
    try
    {
      using var client = new UdpClient(new IPEndPoint(local, 0));
      ConfigureSocket(client.Client);
      bool multicast = destination.Equals(_group);
      if (multicast)
      {
        client.Client.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastInterface, local.GetAddressBytes());
        client.Client.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastTimeToLive, MulticastTtl);
      }
      using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
      timeout.CancelAfter(250);
      await client.SendAsync(_query.AsMemory(), new IPEndPoint(destination, MulticastPort), timeout.Token);
      while (!timeout.IsCancellationRequested && peers.Count < 512)
      {
        var response = await client.ReceiveAsync(timeout.Token);
        var sender = response.RemoteEndPoint;
        if (sender.Port != MulticastPort || (!multicast && !sender.Address.Equals(destination)))
          continue;
        try
        {
          var peer = Peer.FromMulticastString(Encoding.UTF8.GetString(response.Buffer));
          if (peer.IsEmpty || peer.InterfaceId.Length == 0 || peer.SenderType == Beam.SenderTypes.None ||
              !Enum.IsDefined(peer.SenderType) || response.Buffer.AsSpan().Contains((byte)0) ||
              !IPAddress.TryParse(peer.IP, out var address) || !IsUnicast(address))
            continue;
          bool loopback = IPAddress.IsLoopback(local) && IPAddress.IsLoopback(sender.Address);
          if (peer.ConnectionType == ConnectionTypes.Pipe)
          {
            if (loopback && IPAddress.IsLoopback(address))
              peers.Add(peer);
          }
          else if (peer.ConnectionType == ConnectionTypes.Socket && peer.Port is > 0 and <= 65535 &&
                   (loopback || (!IPAddress.IsLoopback(address) && sender.Address.Equals(address))))
            peers.Add(peer);
        }
        catch (Exception ex) when (ex is ArgumentException or FormatException or OverflowException) { }
      }
    }
    catch (OperationCanceledException) when (!token.IsCancellationRequested) { }
    catch (Exception ex) when (ex is SocketException or NotSupportedException)
    {
      Module.Log($"Peer discovery from {local} to {destination}: {ex.GetType().Name} ({ex.Message})", ObsLogLevel.Warning);
    }
    return peers;
  }

  internal static async Task<Peer> ResolveAsync(Peer currentPeer, IPAddress? fallback, CancellationToken token)
  {
    var peers = await DiscoverAsync(fallback, token);
    var match = default(Peer);
    int matches = 0;
    foreach (var peer in peers)
    {
      if (peer.ConnectionType != currentPeer.ConnectionType || peer.SenderType != currentPeer.SenderType ||
          peer.Identifier != currentPeer.Identifier || peer.InterfaceId != currentPeer.InterfaceId ||
          peer.SenderVersionString != Module.ModuleVersionString)
        continue;
      if (peer.IP == currentPeer.IP && peer.Port == currentPeer.Port)
        return peer;
      matches++;
      match = peer;
    }
    return matches == 1 ? match : default;
  }
}
