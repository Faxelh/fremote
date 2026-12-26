package com.faxel.fremote

/** Un signal prêt à émettre : fréquence porteuse, puis durées allumé/éteint en microsecondes. */
class Signal(val porteuse: Int, val durees: IntArray)

/**
 * Transforme un code court (« NEC:4:8 ») en signal infrarouge.
 * Sans dépendance Android : vérifiable seul, code par code.
 */
object CodesInfrarouge {

    /** [bascule] change à chaque appui : RC5 et RC6 s'en servent pour distinguer deux appuis. */
    fun signal(code: String, bascule: Boolean = false): Signal? = try {
        val p = code.split(":")
        if (p.size != 3) null
        else if (p[0] == "raw") Signal(p[1].toInt(), pair(p[2].split(",").map { it.toInt() }))
        else encoder(p[0], p[1].toLong(16), p[2].toLong(16), bascule)
    } catch (e: NumberFormatException) {
        null
    }

    /** Une seule trame, sans répétition. */
    fun trame(protocole: String, a: Long, c: Long, bascule: Boolean): List<Int>? = when (protocole) {
        "NEC" -> nec(octet(a) or (octet(a.inv()) shl 8) or (octet(c) shl 16) or (octet(c.inv()) shl 24), 32)
        "NECext" -> nec((a and 0xFFFF) or ((c and 0xFFFF) shl 16), 32)
        "NEC42" -> nec((a and 0x1FFF) or ((a.inv() and 0x1FFF) shl 13) or (octet(c) shl 26) or (octet(c.inv()) shl 34), 42)
        "NEC42ext" -> nec((a and 0x3FFFFFF) or ((c and 0xFFFF) shl 26), 42)
        "Samsung32" -> espaces(
            octet(a) or (octet(a) shl 8) or (octet(c) shl 16) or (octet(c.inv()) shl 24),
            32, 4500, 4500, 550, 1650, 550,
        )
        "RCA" -> espaces(
            (a and 0xF) or (octet(c) shl 4) or ((a.inv() and 0xF) shl 12) or (octet(c.inv()) shl 16),
            24, 4000, 4000, 500, 2000, 1000,
        )
        "Pioneer" -> espaces(
            octet(a) or (octet(a.inv()) shl 8) or (octet(c) shl 16) or (octet(c.inv()) shl 24),
            32, 8500, 4225, 500, 1500, 500,
        )
        "Kaseikyo" -> kaseikyo(a, c)
        "SIRC" -> sony((c and 0x7F) or ((a and 0x1F) shl 7), 12)
        "SIRC15" -> sony((c and 0x7F) or ((a and 0xFF) shl 7), 15)
        "SIRC20" -> sony((c and 0x7F) or ((a and 0x1FFF) shl 7), 20)
        "RC5", "RC5X" -> rc5(a, c, protocole == "RC5X", bascule)
        "RC6" -> rc6(a, c, bascule)
        else -> null
    }

    private fun encoder(protocole: String, a: Long, c: Long, bascule: Boolean): Signal? {
        val t = trame(protocole, a, c, bascule) ?: return null
        val duree = t.sum()
        return when (protocole) {
            // Une vraie télécommande NEC envoie la trame, puis « touche tenue ».
            "NEC", "NECext", "NEC42", "NEC42ext" ->
                Signal(38000, pair(t + (110_000 - duree) + listOf(9000, 2250, 560)))
            "Samsung32" -> Signal(38000, repeter(t, 2, 46_000))
            "RCA" -> Signal(38000, repeter(t, 3, 8_000))
            "Pioneer" -> Signal(40000, repeter(t, 2, 26_000))
            "Kaseikyo" -> Signal(37000, repeter(t, 2, 74_000))
            // Sony ignore un ordre reçu moins de trois fois.
            "SIRC", "SIRC15", "SIRC20" -> Signal(40000, repeter(t, 3, 45_000 - duree))
            else -> Signal(36000, repeter(t, 2, 114_000 - duree))
        }
    }

    private fun octet(v: Long) = v and 0xFF

    /** Android veut un nombre pair de durées sur certains appareils : on finit par un silence. */
    private fun pair(d: List<Int>): IntArray =
        (if (d.size % 2 == 0) d else d + 10_000).toIntArray()

    private fun repeter(t: List<Int>, fois: Int, pause: Int): IntArray {
        val out = ArrayList<Int>()
        repeat(fois) { i ->
            if (i > 0) out += pause
            out += t
        }
        return pair(out)
    }

    /** Bits codés par la longueur du silence, poids faible d'abord, puis une impulsion d'arrêt. */
    private fun espaces(v: Long, bits: Int, m0: Int, s0: Int, marque: Int, un: Int, zero: Int): List<Int> {
        val out = arrayListOf(m0, s0)
        for (i in 0 until bits) {
            out += marque
            out += if ((v shr i) and 1L == 1L) un else zero
        }
        out += marque
        return out
    }

    private fun nec(v: Long, bits: Int) = espaces(v, bits, 9000, 4500, 560, 1690, 560)

    private fun kaseikyo(a: Long, c: Long): List<Int> {
        val fabricant = (a shr 8) and 0xFFFF
        val d0 = fabricant and 0xFF
        val d1 = fabricant shr 8
        var parite = d0 xor d1
        parite = (parite and 0xF) xor (parite shr 4)
        val d2 = (parite and 0xF) or (((a shr 4) and 0xF) shl 4)
        val d3 = (a and 0xF) or ((c and 0xF) shl 4)
        val d4 = (((a shr 24) and 3) shl 6) or ((c shr 4) and 0x3F)
        val d5 = d2 xor d3 xor d4
        val v = d0 or (d1 shl 8) or (d2 shl 16) or (d3 shl 24) or (d4 shl 32) or (d5 shl 40)
        return espaces(v, 48, 3456, 1728, 432, 1296, 432)
    }

    /** Sony code les bits par la longueur de l'impulsion. */
    private fun sony(v: Long, bits: Int): List<Int> {
        val out = arrayListOf(2400, 600)
        for (i in 0 until bits) {
            out += if ((v shr i) and 1L == 1L) 1200 else 600
            if (i < bits - 1) out += 600
        }
        return out
    }

    private fun rc5(a: Long, c: Long, etendu: Boolean, bascule: Boolean): List<Int> {
        val bits = ArrayList<Boolean>()
        bits += true
        bits += !etendu
        bits += bascule
        for (i in 4 downTo 0) bits += (a shr i) and 1L == 1L
        for (i in 5 downTo 0) bits += (c shr i) and 1L == 1L
        // Un « 1 » : silence puis impulsion.
        val demis = ArrayList<Pair<Boolean, Int>>()
        for (b in bits) {
            demis += !b to 889
            demis += b to 889
        }
        return fusion(demis)
    }

    private fun rc6(a: Long, c: Long, bascule: Boolean): List<Int> {
        val demis = arrayListOf(true to 2666, false to 889)
        fun bit(b: Boolean, d: Int = 444) {
            demis += b to d
            demis += !b to d
        }
        bit(true)
        repeat(3) { bit(false) }
        bit(bascule, 888)
        for (i in 7 downTo 0) bit((a shr i) and 1L == 1L)
        for (i in 7 downTo 0) bit((c shr i) and 1L == 1L)
        return fusion(demis)
    }

    /** Colle les demi-bits de même niveau ; le signal commence et finit par une impulsion. */
    private fun fusion(demis: List<Pair<Boolean, Int>>): List<Int> {
        val utiles = demis.dropWhile { !it.first }.dropLastWhile { !it.first }
        val out = ArrayList<Int>()
        var niveau: Boolean? = null
        for ((n, d) in utiles) {
            if (n == niveau) out[out.size - 1] += d else out += d
            niveau = n
        }
        return out
    }
}
