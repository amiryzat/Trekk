package com.amiryzat.trekk

import com.amiryzat.trekk.domain.Asset
import com.amiryzat.trekk.domain.AssetValue
import org.json.JSONArray
import org.json.JSONObject

// How the things added to Net Worth are stored: the names of NetWorth.swift.

val AssetType = ItemType<Asset>("asset", { asset ->
    put("name", asset.name); put("isDebt", asset.isDebt); put("note", asset.note)
    put("values", JSONArray(asset.values.map { JSONObject().putDay("date", it.date).put("amountSen", it.amountSen) }))
}, { id -> Asset(id, getString("name"), getBoolean("isDebt"), getJSONArray("values").list().map { it as JSONObject; AssetValue(it.appleDay("date")!!, it.getLong("amountSen")) }, text("note")) })
