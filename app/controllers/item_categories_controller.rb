class ItemCategoriesController < ApplicationController
  before_action :set_item_category, only: %i[ edit update destroy ]
  before_action :load_parent_options, only: %i[ new create edit update ]

  def new
    @item_category = Current.tenant.item_categories.build(parent_id: params[:parent_id])
  end

  def create
    @item_category = Current.tenant.item_categories.build(item_category_params)

    if @item_category.save
      redirect_to items_path(category: @item_category.id), notice: "分類を登録しました。"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @item_category.update(item_category_params)
      redirect_to items_path(category: @item_category.id), notice: "分類を更新しました。"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # 分類ツリーのドラッグ並び替え: 同じ親を持つ兄弟の全 id を新しい順で受け取り、position を付け直す
  def reorder
    ids = Array(params[:ids]).map(&:to_i)
    siblings = Current.tenant.item_categories.where(parent_id: params[:parent_id].presence)
    unless ids.size == siblings.size && (ids - siblings.pluck(:id)).empty?
      return head :unprocessable_entity
    end

    ItemCategory.transaction do
      ids.each_with_index { |id, index| siblings.find(id).update!(position: index) }
    end
    head :ok
  end

  def destroy
    descendant_count = @item_category.descendants.size
    item_count = @item_category.subtree_item_count
    @item_category.destroy
    notice = "分類を削除しました。"
    if descendant_count > 0 && item_count > 0
      notice += "この下の中分類・小分類#{descendant_count}件・品目#{item_count}件も一緒に、すべて削除しました。"
    elsif descendant_count > 0
      notice += "この下の中分類・小分類#{descendant_count}件も一緒に、すべて削除しました。配下の品目はありませんでした。"
    elsif item_count > 0
      notice += "品目#{item_count}件も一緒に削除しました。"
    else
      notice += "配下の品目はありませんでした。"
    end
    redirect_to items_path, notice: notice, status: :see_other
  end

  private
    def set_item_category
      @item_category = Current.tenant.item_categories.find(params.expect(:id))
    end

    # 親の選択肢: 編集中の分類とその配下は選べない（循環防止）
    def load_parent_options
      excluded = @item_category&.persisted? ? @item_category.subtree_ids : []
      @parent_options = ItemCategory.tree_options(Current.tenant).reject { |(_, id)| excluded.include?(id) }
    end

    def item_category_params
      params.expect(item_category: %i[ name parent_id position ])
    end
end
