-- Vérifie le découpage du pourcentage en partie entière et décimale (Shared.PercentFormat) : arrondi au dixième,
-- erreurs de flottant absorbées.
return function(T, Loader)
	local loader = Loader.new()
	local PercentFormat = loader:require("src/shared/PercentFormat")

	-- Cette méthode permet de vérifier un découpage lorsqu'un cas de test donne une valeur et ses deux parties attendues.
	local function expectSplit(value: number, whole: number, decimal: number)
		local gotWhole, gotDecimal = PercentFormat.split(value)
		T.expectEqual(gotWhole, whole)
		T.expectEqual(gotDecimal, decimal)
	end

	T.describe("PercentFormat", function()
		T.it("découpe les valeurs entières et à une décimale", function()
			expectSplit(0, 0, 0)
			expectSplit(1.5, 1, 5)
			expectSplit(999.9, 999, 9)
		end)

		T.it("arrondit au dixième le plus proche, la moitié montant", function()
			expectSplit(12.04, 12, 0)
			expectSplit(12.05, 12, 1)
			expectSplit(12.96, 13, 0)
		end)

		T.it("absorbe les erreurs de flottant accumulées", function()
			expectSplit(0.1 + 0.2, 0, 3)
			expectSplit(0.1 * 3 + 11.7, 12, 0)
		end)

		T.it("ne descend jamais sous zéro", function()
			expectSplit(-3, 0, 0)
		end)
	end)
end
