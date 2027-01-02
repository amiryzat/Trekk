package com.amiryzat.trekk

import com.amiryzat.trekk.domain.Asset
import com.amiryzat.trekk.domain.AssetValue
import com.amiryzat.trekk.domain.QrBackground
import com.amiryzat.trekk.domain.QrLookItem
import org.json.JSONArray
import org.json.JSONObject

// How the things added to Net Worth are stored: the names of NetWorth.swift.

val AssetType = ItemType<Asset>("asset", { asset ->
    put("name", asset.name); put("isDebt", asset.isDebt); put("note", asset.note)
    put("values", JSONArray(asset.values.map { JSONObject().putDay("date", it.date).put("amountSen", it.amountSen) }))
}, { id -> Asset(id, getString("name"), getBoolean("isDebt"), getJSONArray("values").list().map { it as JSONObject; AssetValue(it.appleDay("date")!!, it.getLong("amountSen")) }, text("note")) })

private fun JSONObject.numbers(name: String) = optJSONArray(name)?.let { list -> List(list.length()) { list.getDouble(it) } }

val QrLookType = ItemType<QrLookItem>("qrLook", {
    putOpt("design", it.design); putOpt("layout", it.layout); putOpt("hidesNumber", it.hidesNumber); putOpt("blur", it.blur)
    putOpt("poster", it.poster?.let { list -> JSONArray(list) }); putOpt("card", it.card?.let { list -> JSONArray(list) })
}, { id ->
    QrLookItem(if (has("design")) getString("design") else null, if (has("layout")) getString("layout") else null,
        if (has("hidesNumber")) getBoolean("hidesNumber") else null, if (has("blur")) getDouble("blur") else null, numbers("poster"), numbers("card"), id)
})

val QrBackgroundType = ItemType<QrBackground>("qrPhoto", { put("photo", it.photo) }, { id -> QrBackground(getString("photo"), id) })
