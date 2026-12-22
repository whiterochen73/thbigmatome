class CostSerializer < ActiveModel::Serializer
  attributes :id, :name, :start_date, :end_date, :rules_year
end
