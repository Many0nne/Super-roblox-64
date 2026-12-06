-- Vérifie que le chargeur de tests lit bien les modules de src/.
return function(T, Loader)
	T.describe("GameConfig", function()
		T.it("fixe le plan de combat", function()
			local GameConfig = Loader.new():require("src/shared/GameConfig")
			T.expectEqual(GameConfig.PLANE_Z, 0)
		end)
	end)
end
