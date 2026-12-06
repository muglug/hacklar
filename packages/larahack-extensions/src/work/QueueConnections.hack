namespace Lara;

use namespace HH\Lib\{C, Regex};
type QueueTransportFactory = (function(
  \Illuminate\Database\Connection,
  string,
  bool,
): ?\Lara\QueueTransport);
