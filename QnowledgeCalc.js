.pragma library

var DEG_TO_RAD = Math.PI / 180
var RAD_TO_DEG = 180 / Math.PI
var LEXER = /\s*(?:((?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+\-]?\d+)?)|([a-zA-Z]+)|(\*\*|[+\-*/^(),!]))/gy
var TRAILING_WS = /^\s*$/

var FUNCTIONS = {
    sin:   function(a) { return Math.sin(a[0] * DEG_TO_RAD) },
    cos:   function(a) { return Math.cos(a[0] * DEG_TO_RAD) },
    tan:   function(a) { return Math.tan(a[0] * DEG_TO_RAD) },
    asin:  function(a) { return Math.asin(a[0]) * RAD_TO_DEG },
    acos:  function(a) { return Math.acos(a[0]) * RAD_TO_DEG },
    atan:  function(a) { return Math.atan(a[0]) * RAD_TO_DEG },
    sqrt:  function(a) { return Math.sqrt(a[0]) },
    cbrt:  function(a) { return Math.cbrt(a[0]) },
    abs:   function(a) { return Math.abs(a[0]) },
    ln:    function(a) { return Math.log(a[0]) },
    log:   function(a) { return Math.log10(a[0]) },
    exp:   function(a) { return Math.exp(a[0]) },
    floor: function(a) { return Math.floor(a[0]) },
    ceil:  function(a) { return Math.ceil(a[0]) },
    round: function(a) { return Math.round(a[0]) },
    min:   function(a) { return Math.min.apply(Math, a) },
    max:   function(a) { return Math.max.apply(Math, a) }
}

function formatNumber(value) {
    if (!isFinite(value)) return ""
    if (Math.abs(value) < 1e-12) value = 0
    return String(Number(value.toPrecision(10)))
}

function evaluate(input) {
    var source = String(input || "")
    var tokens = []
    var position = 0

    while (position < source.length) {
        LEXER.lastIndex = position
        var match = LEXER.exec(source)
        if (!match) {
            if (TRAILING_WS.test(source.slice(position))) break
            return null
        }
        position = LEXER.lastIndex
        if (match[1] !== undefined) tokens.push({ type: "number", value: Number(match[1]) })
        else if (match[2] !== undefined) tokens.push({ type: "name", value: match[2].toLowerCase() })
        else tokens.push({ type: "symbol", value: match[3] })
    }
    if (!tokens.length) return null

    var index = 0
    var failed = false
    function fail() { failed = true; return NaN }
    function peek(value) { return !failed && index < tokens.length && tokens[index].value === value }
    function take() { return tokens[index++] }

    function expression() {
        var value = product()
        while (peek("+") || peek("-")) {
            var op = take().value
            var rhs = product()
            value = op === "+" ? value + rhs : value - rhs
        }
        return value
    }
    function product() {
        var value = unary()
        while (peek("*") || peek("/")) {
            var op = take().value
            var rhs = unary()
            if (op === "/" && rhs === 0) return fail()
            value = op === "*" ? value * rhs : value / rhs
        }
        return value
    }
    function unary() {
        if (peek("+")) { take(); return unary() }
        if (peek("-")) { take(); return -unary() }
        return power()
    }
    function power() {
        var value = postfix()
        if (peek("^") || peek("**")) {
            take()
            var exp = unary()
            if (failed) return NaN
            value = Math.pow(value, exp)
        }
        return value
    }
    function postfix() {
        var value = primary()
        while (peek("!")) {
            take()
            if (value < 0 || value > 170 || Math.floor(value) !== value) return fail()
            var result = 1
            for (var i = 2; i <= value; i++) result *= i
            value = result
        }
        return value
    }
    function primary() {
        if (failed || index >= tokens.length) return fail()
        var token = take()
        if (token.type === "number") return token.value
        if (token.value === "(") {
            var nested = expression()
            if (!peek(")")) return fail()
            take()
            return nested
        }
        if (token.type !== "name") return fail()
        if (token.value === "pi") return Math.PI
        if (token.value === "e") return Math.E
        var fn = FUNCTIONS[token.value]
        if (!fn || !peek("(")) return fail()
        take()
        var args = [expression()]
        while (peek(",")) { take(); args.push(expression()) }
        if (!peek(")")) return fail()
        take()
        return fn(args)
    }

    var value = expression()
    if (failed || index !== tokens.length || !isFinite(value)) return null
    return { value: formatNumber(value) }
}
