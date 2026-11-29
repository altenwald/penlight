//// Portable JSON boundary for native runtime observations and report exports.

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result

pub type Value {
  Null
  Bool(Bool)
  Int(Int)
  Float(Float)
  Text(String)
  Array(List(Value))
  Object(List(#(String, Value)))
}

fn decoder() -> decode.Decoder(Value) {
  use <- decode.recursive
  decode.one_of(decode.map(decode.int, Int), [
    decode.map(decode.float, Float),
    decode.map(decode.string, Text),
    decode.map(decode.optional(decode.bool), fn(x) {
      case x {
        None -> Null
        Some(b) -> Bool(b)
      }
    }),
    decode.map(decode.list(decoder()), Array),
    decode.map(decode.dict(decode.string, decoder()), fn(d) {
      Object(dict.to_list(d))
    }),
  ])
}

pub fn parse(text: String) -> Result(Value, String) {
  json.parse(text, decoder()) |> result.map_error(fn(_) { "Invalid JSON" })
}

pub fn encode(value: Value) -> String {
  value |> to_json |> json.to_string
}

fn to_json(value: Value) -> json.Json {
  case value {
    Null -> json.null()
    Bool(b) -> json.bool(b)
    Int(n) -> json.int(n)
    Float(n) -> json.float(n)
    Text(s) -> json.string(s)
    Array(xs) -> json.array(xs, to_json)
    Object(xs) -> json.object(list.map(xs, fn(p) { #(p.0, to_json(p.1)) }))
  }
}

pub fn fields(value: Value) -> List(#(String, Value)) {
  case value {
    Object(xs) -> xs
    _ -> []
  }
}

pub fn get(value: Value, key: String) -> Value {
  fields(value) |> list.key_find(key) |> result.unwrap(Null)
}

pub fn set(value: Value, key: String, item: Value) -> Value {
  Object([#(key, item), ..list.filter(fields(value), fn(p) { p.0 != key })])
}

pub fn items(value: Value) -> List(Value) {
  case value {
    Array(xs) -> xs
    _ -> []
  }
}

pub fn text(value: Value) -> String {
  case value {
    Text(s) -> s
    _ -> ""
  }
}

pub fn number(value: Value) -> Float {
  case value {
    Int(n) -> int.to_float(n)
    Float(n) -> n
    _ -> 0.0
  }
}

pub fn integer(value: Value) -> Int {
  case value {
    Int(n) -> n
    Float(n) -> float.truncate(n)
    _ -> 0
  }
}

pub fn boolean(value: Value) -> Bool {
  value == Bool(True)
}

pub fn str(value: Value, key: String) -> String {
  text(get(value, key))
}

pub fn num(value: Value, key: String) -> Float {
  number(get(value, key))
}

pub fn flag(value: Value, key: String) -> Bool {
  boolean(get(value, key))
}

pub fn array(value: Value, key: String) -> List(Value) {
  items(get(value, key))
}

pub fn is_number(value: Value) -> Bool {
  case value {
    Int(_) | Float(_) -> True
    _ -> False
  }
}
