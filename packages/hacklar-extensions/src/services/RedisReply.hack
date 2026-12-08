namespace Hacklar;

// A Redis reply: a scalar, or an array reply of nested replies.
case type RedisScalar = string | int | null;
case type RedisReply = \Hacklar\RedisScalar | vec<mixed>;
